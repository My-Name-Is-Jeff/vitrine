#import "ScreenPreview.h"

// The artist page has a single persistent header. Section switches further
// down the page must not turn it into a second picker or an unrelated list.
UIViewController *SGArtistPreviewPage(NSString *intro, NSArray<SGModSection *> *sections, NSDictionary<NSString *, NSString *> *headerKeys);

// Pass the bindings for the fields the selected look actually renders: logo
// (redesigned) or fade, explore, more, follow, shuffle, verified and listeners.
