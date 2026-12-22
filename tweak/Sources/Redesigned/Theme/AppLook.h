// App looks: Home, Library, the tab bar and the now playing bar drawn as something else, picked on the Appearance page.
// Standard, the default, is the redesign as it is. Each look's colors, type and shapes are one SGRLook (AppLook.m); the
// drawings are code (LookTextures.m), with no picture file.
//
//     AppLook.m            the looks
//     LookPages.x          the backdrop behind Home and Library, their covers and their text
//     LookBars.m           the tab bar and the now playing bar
//     LookTextures.m       the drawings
//     LookPictures.m       the settings row and the small drawing on each card
//
// Spotify's and the redesign's own views stay where they are and keep their touches and VoiceOver; a look draws under
// or over them. Backdrops stand still, so they cost one picture while a page is on screen.
//
// Read at launch. With Standard SGRLookNow() is nil, no hook of LookPages.x is installed and nothing here runs. Main
// thread only.
#import <UIKit/UIKit.h>

#define SGRKeyLook @"spotifyglass.redesign.look"
typedef NS_ENUM(NSInteger, SGRLookKind) {
    SGRLookStandard,
    SGRLookGlossyDay,    // a bay under a bright sky, glossy white bars, dark text
    SGRLookGlossyNight,  // the same bay by moonlight, glossy navy bars
    SGRLookPixel,        // a city at night in coarse pixels, square bars
    SGRLookBubbles,      // the playing cover under water, covers as bubbles
};

@interface SGRLook : NSObject
@property (nonatomic, readonly) SGRLookKind kind;
// Text on the page, white and gray in turn: on Library's page and Home's title and tiles, then gray under Home's shelves.
// nil keeps the page's own.
@property (nonatomic, readonly) UIColor *ink, *dimInk, *shelfDim;
// What a shortcut tile's color is on Home (HomeTiles.m); nil keeps it.
@property (nonatomic, readonly) UIColor *(^tile)(UIColor *color);
// The page's color until its backdrop is drawn, and the backdrop itself, the page's size and on Home `travel` taller: it
// moves up by that much with the first of the scrolling.
@property (nonatomic, readonly) UIColor *ground;
@property (nonatomic, readonly) UIImage *(^backdrop)(CGSize page, BOOL home);
@property (nonatomic, readonly) CGFloat (^travel)(CGSize page);
// Laid over a cover, or nil.
@property (nonatomic, readonly) UIImage *(^overCover)(CGSize size, CGFloat radius);
// The bars: their plate, the chosen tab's, and what is written on them.
@property (nonatomic, readonly) UIImage *(^plate)(CGSize size, CGFloat radius);
@property (nonatomic, readonly) UIImage *(^chosen)(CGSize size);
@property (nonatomic, readonly) UIColor *barInk, *barDim;
@property (nonatomic, readonly) UIColor *chosenGlyph, *chosenInk;
// The look has light plates: Spotify's white glyphs on them are drawn in `ink` or `barInk`.
@property (nonatomic, readonly) BOOL light;
// A disc behind the now playing bar's play button, or nil.
@property (nonatomic, readonly) UIImage *(^playDisc)(CGFloat side);
@end

SGRLook *SGRLookNow(void);
SGRLook *SGRLookOfKind(SGRLookKind kind);   // nil for Standard

@class SGModRow;
SGModRow *SGRLookRow(void);   // the Appearance page's (Kit/SGRAppearanceSettings.m)

#pragma mark - LookBars.m, called by the bars at the end of their own passes

// Navbar/TabBar.x: `platter` is the pane UIKit draws the tabs on.
void SGRLookDressTabBar(UITabBar *bar, UIView *platter, UITabBarItem *chosen);
// NowPlayingBar/NowPlayingBar.x: `glass` is the card's pane.
void SGRLookDressCard(UIVisualEffectView *glass, UIView *bar, CGFloat radius);
