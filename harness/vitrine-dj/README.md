# Vitrine DJ

Vitrine is a mod for the Spotify iOS app. Its Vitrine DJ picks songs on the phone and plays them in Spotify's DJ screen,
for accounts on which Spotify's own AI DJ does not load. The listener starts it from a "Vitrine DJ" row in Your Library,
and can type a request into the DJ's sheet, such as "music for work" or "songs like Radiohead". It plays sets of five
songs. [docs/tweaks.md](../../docs/tweaks.md#vitrine-dj) describes the feature; the code is in
`tweak/Sources/Shared/VitrineDJ/`.

This program checks, on the Mac and without Spotify:

- which songs are picked for a set, and which song a radio is made from (`SGDJSets.m`)
- what a typed request is taken to mean: an artist, a song, an album, playlists, a kind of song such as new ones, or
  nothing, and what is played next when the listener skips two songs of it (`SGDJRequest.m`). `requests.json` holds 119 requests, the meaning each should get, and a copy of what
  Spotify's search found for it on 2026-12-22. For 13 of them it also holds how Apple's on-device model read the
  request on a Mac (`names` and `searched`). The model itself is not run here. The Spotify ids are made up.
- that the message the app sends to start Spotify's DJ is recognised, so that Vitrine DJ can start in its place
  (`SGDJMessages.m`)
- that the "Vitrine DJ" row is added to the items the app loads for Your Library (`SGDJMessages.m`)

Playback is not checked; that needs Spotify. With Xcode installed, run from this directory:

    ./build.sh && ./build/vitrine-dj

It prints `all passed`, or the checks that failed. Two more commands print what the code makes of requests:
`./build/vitrine-dj words <file>` for a file with one request a line, and `./build/vitrine-dj heard requests.json` with
the playlists, artist or song picked for each.
