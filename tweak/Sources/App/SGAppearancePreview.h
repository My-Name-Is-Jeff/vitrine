#import "Settings/SGModPage.h"

// Builds Appearance with a small live, local rendering of the stored accent, background and glass preferences.
// The preview never changes the app's glass configuration or starts playback.
SGModPage *SGAppearancePageWithPreview(BOOL redesigned, NSArray<SGModSection *> *sections);
