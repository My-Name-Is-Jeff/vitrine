# Vitrine DJ

Vitrine is a mod for the Spotify iOS app. Spotify has a DJ that picks songs and talks between them, but its server
refuses it to Free accounts. Vitrine DJ takes its place: it picks songs on the phone, in sets of five, and shows them in
the screen Spotify made for its DJ. It can say a sentence when a set starts. The listener starts it from a row in Your
Library, and can type a request such as "music for work" or "songs like Radiohead".
[docs/tweaks.md](../../docs/tweaks.md#vitrine-dj) describes the feature; the code is in `tweak/Sources/Shared/VitrineDJ/`.

The program in this directory checks, on the Mac and without Spotify:

- which songs are picked for a set, and from which song the DJ makes a radio, the endless list Spotify makes from one
  song (`SGDJSets.m`)
- that a set goes in the queue before the songs the listener had queued when the DJ started (`SGDJSets.m`)
- that no song the listener queued is lost or comes back twice (`SGDJKeeper.m`, checked by `queue.m`; see below)
- what a request is taken to mean, and what plays next when the listener skips two songs of a request (`SGDJRequest.m`)
- which sentence the DJ says, and how titles and names go into it (`SGDJLines.m`)
- that Vitrine recognises the two messages with which Spotify's app starts its DJ and lists Your Library, and answers
  them itself (`SGDJMessages.m`)

Playback and the sound of the voice are not checked; they need Spotify. With Xcode installed, run from this directory:

    ./build.sh && ./build/vitrine-dj

It prints each check, and at the end `all passed` or how many failed. Two more commands show what the code makes of requests:

- `./build/vitrine-dj words <file>` reads a text file with one request a line and prints the words that Spotify's search is
  asked for. For `play some Drake` these are `Drake` and `drake mix`; the search ignores capitals.
- `./build/vitrine-dj heard requests.json` prints what each request in the file is taken to mean: `play some Drake`
  gives `artist Drake`. Another file in the same form works too.

## queue.m

When the DJ starts, the listener may have songs queued. They wait behind the DJ's, and Spotify drops them when something else is
played. Vitrine stores them and puts them back. `queue.m` runs that code against a stand-in for Spotify's player, and controls
its clock. The stand-in can refuse a command, carry it out late, carry it out and never answer, or lose it. It can also be
closed between any two steps.

After some cases written by hand it makes 32,000 random runs, each of 25 steps. A step is a start of the DJ, a skip, an album, a song
queued for the first or the second time, a song moved or taken out, a fault, a close of Spotify, or Spotify suspended or woken. Half of the
runs have two devices. After a run it compares the songs the listener queued with those that played or are still in the queue. A run
fails when a song was lost, or when one came twice with one device. The program only counts the runs in which a song that was taken
out came back, and those in which two devices put a song back twice. [docs/tweaks.md](../../docs/tweaks.md#playing-and-the-listeners-queue)
says when these happen, under "Known limits". A song that was queued twice does not count as lost while one of the two is there. Nor
does one that was queued while the app was suspended, in the runs where a close drops it.

The runs are the same each time the program is started. For the first few that fail it prints the number of the run (`seed`), the songs that were lost
(`-x`) or doubled (`+x`), and the steps as numbers. The function `random_` in `queue.m` says what each number does. There is no
command for one run alone: change the loop in `random_` for that.

The stand-in copies what Spotify 9.1.90 was seen to do. Spotify may do more than was seen, so a change to `SGDJKeeper.m` also needs
a try in Spotify. Two things were never looked at. One is whether songs queued by hand are still there after Spotify was closed during a session: in half
of the random runs the stand-in keeps them, and in the other half it drops them. The other is whether Spotify, once opened again, gives
new songs in the queue the same uids (its ids for the songs in a queue) as earlier ones: in half of the runs it does.

## requests.json

The requests, each with the meaning it should get and what Spotify's search answered to it on 2026-12-22. The Spotify ids
in it are made up, but keep the beginning Spotify gives them: `37i9dQZF1` for its own playlists, and `37i9dQZF1E` for those it
makes for one listener. The program tells the two apart by it. An entry, shortened:

    {"ask": "play some Drake", "want": "artist Drake",
     "found": [{"uri": "spotify:artist:20", "name": "Drake"},
               {"uri": "spotify:playlist:21", "name": "BEST OF DRAKE", "count": 107}],
     "mixes": [{"uri": "spotify:playlist:37i9dQZF1EI30", "name": "Drake Mix", "made": true, "count": 50}]}

- `ask` is what the listener types.
- `want` is the meaning it should get, one of these:
  - `artist`, `like`, `song`, `album` or `without`, and a name
  - `playlists` and a regular expression, which has to match the name or a tag of each picked playlist
  - `kind 1` for songs the listener knows, `kind 2` for new ones, `kind 4` for popular ones
  - `anything` for a request that leaves the choice to the DJ, and `nothing` for one that nothing fits
- `found` is what the search answered to the words, and `mixes` to the words with "mix" after them. In a result, `count` is a
  playlist's number of songs, `made` marks a playlist of Spotify's own, `tags` says what one of Spotify's playlists
  is about, and `artist` and `artists` are those of a song or an album.
- Some entries also hold what Apple's language model read in the request, recorded on a Mac, since this program does not run
  the model: `names` are the artists and songs it named, and `searched` are the searches it suggested, each with its
  answers. `artists` holds the search's answers for `names`.

To add a request, copy an entry with the same kind of `want` and change it. The repository has no tool that records
Spotify's answers. Write a few results by hand: the one that should be picked, and some that should not. The program reads
the file when it runs, so it need not be built again.
