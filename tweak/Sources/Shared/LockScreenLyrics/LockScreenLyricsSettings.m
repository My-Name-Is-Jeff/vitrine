#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/Lyrics/Lyrics.h"
#import "LockScreenLyrics.h"

SGModRow *SGLockScreenLyricsRow(void) {
    return SGNeedsRestart(SGOptionRow(@"Lock screen lyrics", @"Current line in place of the artist", SGKeyLockScreenLyrics));
}

SGModRow *SGLockScreenArtistInTitleRow(void) {
    SGModRow *row = SGOptionRow(@"Artist in the title", @"While a line is sung, the title reads Song · Artist and the row under it holds the line", SGKeyLockScreenArtistInTitle);
    row.waitsOn = SGKeyLockScreenLyrics;
    return SGNeedsRestart(row);
}

SGModRow *SGLockScreenTranslationRow(void) {
    SGModRow *row = SGOptionRow(@"Lock screen translation", @"The line's translation in its place, when the lyrics have one", SGKeyLockScreenTranslation);
    row.waitsOn = SGKeyLockScreenLyrics;
    return SGNeedsRestart(row);
}
