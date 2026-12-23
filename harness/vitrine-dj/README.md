# Vitrine DJ

Vitrine is a mod for the Spotify iOS app. Spotify has a DJ that picks songs and talks between them, but its server
refuses it to Free accounts. Vitrine DJ takes its place, on Free and Premium accounts alike, once it is switched on in Vitrine settings › DJ: it picks songs on the phone, in sets of five, and shows them in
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
- when the DJ speaks over a song and when before it, and that the music always gets its sound back (`SGDJTalk.m`, checked by `talk.m`; see below)
- that Vitrine recognises the two messages with which Spotify's app starts its DJ and lists Your Library, and answers
  them itself (`SGDJMessages.m`)

Spotify's own playback and how the voice sounds are not checked; they need Spotify. With Xcode installed, run from this directory:

    ./build.sh && ./build/vitrine-dj

It prints each check, and at the end `all passed` or how many failed. Two more commands show what the code makes of requests:

- `./build/vitrine-dj words <file>` reads a text file with one request a line and prints the words that Spotify's search is
  asked for. For `play some Drake` these are `Drake` and `drake mix`; the search ignores capitals.
- `./build/vitrine-dj heard requests.json` prints what each request in the file is taken to mean: `play some Drake`
  gives `artist Drake`. Another file in the same form works too, see [requests.json](#requestsjson).

## queue.m

When the DJ starts, the listener may have songs queued. They wait behind the DJ's songs, and Spotify drops them when the
listener starts something else, such as an album. `SGDJKeeper.m` stores them and those queued later, and puts them back once something else plays, or when Spotify was closed and opened
during the DJ's session. `queue.m` runs that file against a stand-in for Spotify's player, on a
made-up clock, so that waits of many seconds take no time. The stand-in can refuse a command, carry it out late, carry it out and
never answer, or lose it. Spotify can also be closed at any moment.

The stand-in copies what was seen in Spotify 9.1.90
([docs/tweaks.md](../../docs/tweaks.md#playing-and-the-listeners-queue)). Spotify may do more than was seen, so a change to
`SGDJKeeper.m` also needs a try in Spotify. When Spotify 9.1.90 is closed and opened during a
session, the songs that were queued by hand since the DJ started are still in its queue. Another version may drop them, so the stand-in can keep or drop them.

The program first runs cases written by hand, each a short story such as "the DJ starts, Spotify is closed, an album plays". Then it makes
16,000 random runs, 4,000 in each of four groups: one or two devices, with a Spotify that keeps the songs queued by hand when it is closed or one that drops them. Two devices
stand for two phones with Vitrine DJ on one account. They share Spotify's queue, and each stores the listener's songs for itself.

A run has 25 steps. In a step the listener starts the DJ, skips, plays an album, or queues, moves or removes a song; or the stand-in
refuses or loses a command; or Spotify is closed, suspended (it hears of no change to the queue) or woken. At the end the program
compares the songs the listener queued with those that played or are in the queue. It prints a line for each of the four groups, such as:

    ok    4000 sessions at random (one device, closing keeps what was queued by hand; in 265 a removed song came back, in 0 a song came twice, in 460 one of several copies was lost)

- **All four lines should say `ok`.** A line says `FAIL` when a song was lost. With one device it also says `FAIL` when a song came twice. A song that was
  queued more than once counts as lost when no copy of it is left. A case written by hand prints `FAIL`, what it got and what it should have got.
  The program makes the same runs every time, so a failure comes from a change to the code.
- **The three numbers at the end of a line** count known limits. A removed song comes back mostly when it was removed while Spotify was suspended, so
  that `SGDJKeeper.m` did not hear of it. With two devices a song can come twice, because both put it back at the same time.
  A song that was queued more than once can lose some of its copies.
  Note the numbers before a change to `SGDJKeeper.m`: the change should not raise them.
- **One loss does not count as a failure:** a song that was queued while Spotify was suspended is lost when Spotify is then closed and drops it. The code
  cannot know about it.

[docs/tweaks.md](../../docs/tweaks.md#playing-and-the-listeners-queue) has all known limits.

### When a random run fails

For the first few runs that fail, the program prints a line such as this:

    seed 29177: -w after 1 1 0 6 13 9 10 3 12 12 8 11 5 11 4 12 7 12 9 0 1 6 2 5 5

The `seed` is the run's number. The songs have letters for names: `-w` means that song w was lost, `+w` that it came twice. The numbers are the steps, and the function
`random_` in `queue.m` shows what each does. To run one seed alone, change the first loop in `random_` to
`for (int seed = 29177; seed < 29178; seed++)`, build again, and change it back afterwards. It then runs once in each group.

For a longer test, change 4000 to 40000 in the last lines of `queue.m`. Of those 160,000 runs, 6 fail (2026-12-22), each with a song that
was queued more than once. More than 6 means that a change made it worse.

## talk.m

Before a set, the DJ says a sentence. When the first song's singing would start too soon, the song plays without sound under the sentence and then starts over.
`talk.m` runs this against a stand-in for Spotify's player and sound output, on a made-up clock. It uses `SGDJTalk.m`, and the code that mixes the voice into the music:
`build.sh` copies that part out of `SpeedPitch.x`. In the stand-in, the song and the voice are two constant levels, so a check can tell from the output which of them is heard.

The cases are a pause, a skip, a jump in the song, a song that loads slowly or has a gap, a song that plays on another device, a move to the start that Spotify does not carry out, and a late report of the song before, which must not end the sentence. After each,
the music must have its sound again. All cases run twice, because an output can mark a buffer without sound or leave it unmarked.

## requests.json

The requests for the check of what a request is taken to mean. Each has the meaning it should get and what Spotify's search answered to it on 2026-12-22. The Spotify ids
in it are made up, but keep the beginning Spotify gives them: `37i9dQZF1` for its own playlists, with an `E` after it for those it
makes for one listener. The program uses at most one playlist with that `E` for a request. An entry, shortened:

    {"ask": "play some Drake", "want": "artist Drake",
     "found": [{"uri": "spotify:artist:20", "name": "Drake"},
               {"uri": "spotify:playlist:21", "name": "BEST OF DRAKE", "count": 107}],
     "mixes": [{"uri": "spotify:playlist:37i9dQZF1EI30", "name": "Drake Mix", "made": true, "count": 50}]}

- `ask` is what the listener types.
- `want` is the meaning it should get, one of these:
  - `artist`, `song` or `album` and its name, `like` and the name of what the songs should resemble, or `without` and what to leave out
  - `playlists` and a regular expression, which has to match the name or a tag of each picked playlist
  - `kind 1` for songs the listener knows, `kind 2` for new ones, `kind 4` for popular ones. The numbers are those of `SGDJKind` in
    `SGDJSets.h`
  - `anything` for a request that leaves the choice to the DJ, and `nothing` for one that nothing fits
- `found` is what the search answered to the request's words (`Drake`), and `mixes` what it answered to them with "mix" after them (`drake mix`), which finds
  playlists Spotify makes for the listener. In a result, `count` is a
  playlist's number of songs, `made` marks a playlist that Spotify made, for one listener or for all, `tags` says what one of Spotify's playlists
  is about, and `artist` and `artists` are those of a song or an album.
- Some entries also hold what Apple's language model read in the request, recorded on a Mac, since this program does not run
  the model: `names` are the artists and songs it named, and `searched` are the searches it suggested, each with its
  answers. `artists` holds the search's answers for `names`.

To add a request, copy an entry whose `want` starts with the word you need and change it. Write a few results by hand: the one that should be picked, and some that should not. The program reads
the file when it runs, so it need not be built again.
