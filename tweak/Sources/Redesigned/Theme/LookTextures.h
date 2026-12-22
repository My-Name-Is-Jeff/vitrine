// The app looks' drawings (AppLook.h). Each is drawn once per size and kept as a picture; nothing is drawn per frame.
// All are safe off the main thread.
#import <UIKit/UIKit.h>

// A bay under a wide sky: clouds, a green shore with wind turbines, and the water below it cut open, with light on the
// sea bed and a few fish. `horizon` is where the shore meets the water, in points from the top. `deep` keeps the day's
// water dark enough for white text.
UIImage *SGRTextureBay(CGSize size, CGFloat horizon, BOOL night, BOOL deep);

#pragma mark - glossy

// A bar's plate, lit from above; `night` in navy.
UIImage *SGRTextureGlossPlate(CGSize size, CGFloat radius, BOOL night);
// The chosen tab's.
UIImage *SGRTextureGlossChosen(CGSize size, BOOL night);
// A white rim and a highlight, to lay over a cover.
UIImage *SGRTextureGlossCover(CGSize size, CGFloat radius);
// The green play button without its glyph.
UIImage *SGRTextureGlossDisc(CGFloat side);
