# Vitrine DJ

Vitrine is a mod for the Spotify iOS app. Spotify has a DJ that picks songs and talks between them, but its server
refuses it to Free accounts. Vitrine DJ takes its place on every account, once it is switched on in Vitrine settings › DJ: it picks songs on the phone, in sets of five, and shows them in
the screen Spotify made for its DJ. It can say a sentence when a set starts. The listener starts it from a row in Your
Library, and can type a request such as "music for work" or "songs like Radiohead". Requests are looked up in Spotify's search; where
the iPhone has it, Apple's language model reads them first.
[docs/tweaks.md](../../docs/tweaks.md#vitrine-dj) describes the feature; the code is in `tweak/Sources/Shared/VitrineDJ/`.

The program in this directory checks, on the Mac and without Spotify:

- which songs are picked for a set, and from which song the DJ makes a radio, the endless list Spotify makes from one
  song (`SGDJSets.m`)
- that a set goes in the queue before the songs the listener had queued when the DJ started (`SGDJSets.m`)
- that no song the listener queued is lost or comes back twice (`SGDJKeeper.m`, checked by `queue.m`; see below)
- what a request is taken to mean, and what plays next when the listener skips two songs in a row, which the DJ takes
  as a wrong guess (`SGDJRequest.m`)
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

When the DJ starts, the listener may have songs queued. They wait behind the DJ's songs, and Spotify drops them when
something else is played. `SGDJKeeper.m` stores them and puts them back. `queue.m` runs that file against a stand-in for Spotify's player, on a
made-up clock, so that waits of many seconds take no time. The stand-in can refuse a command, carry it out late, carry it out and
never answer, or lose it. Spotify can also be closed at any moment.

The stand-in copies what was seen in Spotify 9.1.90
([docs/tweaks.md](../../docs/tweaks.md#playing-and-the-listeners-queue)). Spotify may do more than was seen, so a change to
`SGDJKeeper.m` also needs a try in Spotify. Two things about Spotify are not known:

- When Spotify is closed and opened during a session, are the songs that were queued by hand since the DJ started still in its queue?
- Does Spotify, opened again, give new songs uids (its ids for the songs in a queue) that earlier songs had?

The program first runs cases written by hand, each a short story such as "the DJ starts, Spotify is closed, an album plays". Then it makes
32,000 random runs: 4,000 for each combination of the possible answers to these two questions and one or two devices. Two devices
stand for two phones with Vitrine DJ on one account. They share Spotify's queue, and each stores the listener's songs for itself.

A run has 25 steps. In a step the listener starts the DJ, skips, plays an album, or queues, moves or removes a song; or the stand-in
refuses or loses a command; or Spotify is closed, suspended (it hears of no change to the queue) or woken. At the end the program compares the songs the listener queued
with those that played or are in the queue:

- **A failure,** and the program ends with "failed": a song was lost with all its copies, or came twice in a run with one device. In ten times as
  many runs 16 of 320,000 failed (2026-12-22), each with a song that was queued more than once.
- **A known limit that is counted.** The line for each combination says in how many runs a removed song came back, and in how many a song
  came twice, which with two devices is no failure. Note these numbers before a change to `SGDJKeeper.m`: it should not raise them.
- **A known limit that is not reported:** a song was queued more than once, and some of its copies were lost but not all, or a song that was queued while the app was suspended was lost
  because Spotify was then closed.

[docs/tweaks.md](../../docs/tweaks.md#playing-and-the-listeners-queue) lists these limits for the listener, under "Known limits".

Each run has a number, its `seed`, and is the same every time the program is started. For the first few that fail, the program prints the
seed, the songs that were lost (`-x` for the song named x) or doubled (`+x`), and the steps as numbers. The function `random_` in `queue.m` says what
each number does. To run one seed alone, such as 19, change the first loop in `random_` to `for (int seed = 19; seed < 20; seed++)`,
build again, and change it back afterwards. It then runs once for each of the eight combinations.

## requests.json

The requests for the check of what a request is taken to mean. Each has the meaning it should get and what Spotify's search answered to it on 2026-12-22. The Spotify ids
in it are made up, but keep the beginning Spotify gives them: `37i9dQZF1` for its own playlists, and `37i9dQZF1E` for those it
makes for one listener. The program tells the two apart by it. An entry, shortened:

    {"ask": "play some Drake", "want": "artist Drake",
     "found": [{"uri": "spotify:artist:20", "name": "Drake"},
               {"uri": "spotify:playlist:21", "name": "BEST OF DRAKE", "count": 107}],
     "mixes": [{"uri": "spotify:playlist:37i9dQZF1EI30", "name": "Drake Mix", "made": true, "count": 50}]}

- `ask` is what the listener types.
- `want` is the meaning it should get, one of these:
  - `artist`, `song` or `album` and its name, `like` and the name of what the songs should resemble, or `without` and what to leave out
  - `playlists` and a regular expression, which has to match the name or a tag of each picked playlist
  - `kind 1` for songs the listener knows, `kind 2` for new ones, `kind 4` for popular ones
  - `anything` for a request that leaves the choice to the DJ, and `nothing` for one that nothing fits
- `found` is what the search answered to the words that the `words` command prints first, and `mixes` to those with "mix" after them, which finds
  playlists Spotify makes for the listener. In a result, `count` is a
  playlist's number of songs, `made` marks a playlist of Spotify's own, `tags` says what one of Spotify's playlists
  is about, and `artist` and `artists` are those of a song or an album.
- Some entries also hold what Apple's language model read in the request, recorded on a Mac, since this program does not run
  the model: `names` are the artists and songs it named, and `searched` are the searches it suggested, each with its
  answers. `artists` holds the search's answers for `names`.

To add a request, copy an entry whose `want` starts with the word you need and change it. Write a few results by hand: the one that should be picked, and some that should not. The program reads
the file when it runs, so it need not be built again.
