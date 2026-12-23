# Vitrine DJ

Vitrine is a mod for the Spotify iOS app. Its Vitrine DJ picks songs on the phone and plays them in Spotify's DJ screen,
in sets of five. The listener starts it from a row in Your Library, and can type a request such as "music for work" or
"songs like Radiohead". [docs/tweaks.md](../../docs/tweaks.md#vitrine-dj) describes the feature; the code is in
`tweak/Sources/Shared/VitrineDJ/`.

This program checks, on the Mac and without Spotify:

- which songs are picked for a set, which song a radio is made from, and where a set goes in the queue (`SGDJSets.m`)
- what a request is taken to mean, and what plays next when the listener skips two songs of it (`SGDJRequest.m`)
- which sentence the DJ says, and how titles and names go into it (`SGDJLines.m`)
- that the messages Spotify's app sends to start its DJ and to list Your Library are recognised and answered
  (`SGDJMessages.m`)

Playback and the voice's sound are not checked; they need Spotify. With Xcode installed, run from this directory:

    ./build.sh && ./build/vitrine-dj

It prints `all passed`, or the checks that failed. Two more commands show what the code makes of requests:

- `./build/vitrine-dj words <file>` reads a file with one request a line and prints the words that are searched for.
- `./build/vitrine-dj heard requests.json` prints the playlists, artist or song picked for each recorded request.

## requests.json

119 requests, each with the meaning it should get and what Spotify's search found for it on 2026-12-22. Every Spotify id
was replaced with a made-up one.

On an iPhone with Apple Intelligence, a language model on the phone reads the request too. It does not run here. For 13
requests the file holds what it answered on a Mac: `names`, the artists and songs it heard, and `searched`, what
Spotify's search found for the playlist titles it suggested.

To add a request, copy an entry of the same kind, change its words and its answers, and run the program.
