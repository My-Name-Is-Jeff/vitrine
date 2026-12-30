// Owns button dropdown commands for the player and pages. The visual presenter
// is SGRDropdownController, not UIKit's menu provider. Spotify still supplies
// real actions via its hidden sheet and receives picks on its actual rows.
// All submenus, panels, quick tiles and geometry are owned by the presenter.
// Native long-press context menus are not button dropdowns and are unchanged.
// Main-thread only.
#import <UIKit/UIKit.h>

#import "Core/SGPrefs.h"
#import "Core/SGLanguage.h"

// Pinned actions reuse the sheet's actual handlers, state and submenus.
#define SGRPinPrefix @"spotifyglass.redesign.player.menu.pin."
static inline NSString *SGRPinKey(NSString *title) {
    return [SGRPinPrefix stringByAppendingString:title.lowercaseString];
}
#define SGRPlaylistKey @"spotifyglass.redesign.player.menu.playlist"
static inline NSString *SGRGoTitle(NSString *number) {
    if ([number isEqualToString:@"36"]) return @"Go to Album";
    if ([number isEqualToString:@"38"]) return @"Go to Artist";
    return nil;
}

// The player's quick items: what the item says, its symbol, the title of Spotify's row it fires (compared
// without case) and that row's item number, the accessibility identifier of its Encore ListRow on 9.1.78. The
// number is matched first, so a sheet in another language still finds them; the title is the fallback.
static inline NSArray<NSArray<NSString *> *> *SGRMenuQuickItems(void) {
    static NSArray *items;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        items = @[@[SGL(@"Share"), @"square.and.arrow.up", @"share", @"9"],
                  @[SGL(@"Add to Playlist"), @"text.badge.plus", @"add to playlist", @"19"],
                  @[SGL(@"Add to Queue"), @"text.line.last.and.arrowtriangle.forward", @"add to queue", @"11"]];
    });
    return items;
}

static inline NSString *SGRQuickName(NSString *number) {
    if ([number isEqualToString:@"9"]) return @"share";
    if ([number isEqualToString:@"19"]) return @"add to playlist";
    if ([number isEqualToString:@"11"]) return @"add to queue";
    return nil;
}

// The former Show all option supplies the initial choice for ordinary rows until individually edited.
static inline BOOL SGRShortcutOn(NSString *key) {
    BOOL defaultPin = [key isEqualToString:SGRPinPrefix @"go to album"] || [key isEqualToString:SGRPinPrefix @"go to artist"];
    defaultPin |= [key isEqualToString:SGRPinPrefix @"share"] || [key isEqualToString:SGRPinPrefix @"add to playlist"] ||
                  [key isEqualToString:SGRPinPrefix @"add to queue"];
    return SGFlag(key, defaultPin || (![key isEqualToString:SGRPlaylistKey] && SGHidden(@"spotifyglass.redesign.player.menu.allRows")));
}
NSArray<UIMenuElement *> *SGRPlayerShortcuts(NSArray<UIMenuElement *> *rows);

// Items of the mod's own for the menu `button` opens, built afresh every time it opens.
typedef NSArray<UIMenuElement *> *(^SGRMenuItems)(void);
// What the sheet the ⋯ opens now is for ("track", "episode"...). The menu remembers which quick items the last
// sheet of each kind had, so the quick row is right before this sheet has its rows.
typedef NSString *(^SGRMenuKind)(void);

// Makes `button`, the player's ⋯ (a UIControl), open the owned dropdown: the quick row, `items`, then More.
// `kind` may be nil. Called on every layout of the ⋯'s row: it keeps the mod's button on top and over the whole
// ⋯, and replaces `items` and `kind`. The pinned ⋯ of the entity pages needs no call: the Kit records its taps
// (SGRPinnedMoreRecentButton).
void SGRSystemMenuWatch(UIView *button, SGRMenuItems items, SGRMenuKind kind);

// The identifier of the item among `items` that stands for Spotify's own switch for lyrics in the player ("Lyrics • On" in
// its sheet). The menu shows the item only while the sheet has that row, takes the row out of More, and passes a pick on to
// it, so the item's own handler is never run.
#define SGRMenuLyricsSwitch @"com.vitrine.systemmenu.lyricsswitch"

// The mod's button over `button`, which takes the ⋯'s touches once SGRSystemMenuWatch has been called; nil before.
UIControl *SGRSystemMenuFront(UIView *button);

// The menu open from `button` gets its items afresh, in place: a row that keeps the menu up has changed what they say.
// Below iOS 26 only, where the menu is the mod's own; UIKit's is changed by -updateVisibleMenuWithBlock:.
void SGRSystemMenuRefresh(UIView *button);

// Whether `sheet` is the ⋯'s own or one a picked row presented, kept hidden while the menu reads it: it becomes a menu, or is
// presented again to be seen.
BOOL SGRSystemMenuHolds(UIViewController *sheet);
// Whether a sheet of Spotify's is up in the menu's own window, over the app's, where SGTopController does not look.
BOOL SGRSystemMenuShowsSheet(void);

void SGRWatchLegacyLibraryCreateDropdown(UIView *source);
// Claim only the next sorting picker presented by a pinned playlist Sort button.
void SGRNotePlaylistSortSource(UIView *button);
BOOL SGROpenLegacyPlaylistSort(UIView *anchor, UIView *nativeSource);

// The glass the system menu has below iOS 26, on `host` under `key`: SGRMenuGlass (ContextMenuGlass.x) is what the
// menu's platter gets (SGRMenuDim) and what the sliders' panel under the ⋯ takes for its background with a dim
// of its own. Nil while `host` has no size.
static const CGFloat SGRMenuDim = 0.42;
UIView *SGRMenuGlass(UIView *host, const void *key, CGFloat dim);
