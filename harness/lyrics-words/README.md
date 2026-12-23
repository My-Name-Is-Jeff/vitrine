# Lyrics words check

`./build.sh` checks, on the Mac as a Mac Catalyst binary, with no simulator and no network, how a word one source
stars out is found in another source's lyrics (`Shared/LyricsSources/LyricsWordMatch.m`) and put in the lines shown
(`SGKaraokeLinesTakingWords` in `Shared/Lyrics/KaraokeTiming.m`). Every line in it is made up, with harmless words
starred out:

- each form of starred word the sources send (`gr**n`, `gre*n`, `g****`, `*****`, `****`, `****'s`), and the stars
  that hide nothing (a footnote, `*hums*`, `5 * 5`);
- a word that does not fit the letters or their number, that the other source stars out too, or that stands between
  other words, is refused;
- a repeated line takes the word of its own turn, by order and by time;
- word times, joined pieces, backing vocals, the translation and the line's case stay.

It prints `lyrics-words: all checks passed`, or `FAILED line N` with the check that failed. Which sources are asked,
and when, is checked by `../lyrics-walk/`.
