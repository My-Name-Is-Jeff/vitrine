// What the looks' files share: the look's pictures kept by size, and its type. Private to Theme/. All of it expects a
// look other than Standard.
#import <UIKit/UIKit.h>

UIImage *SGRLookPlate(CGSize size, CGFloat radius);
UIImage *SGRLookChosen(CGSize size);
UIImage *SGRLookOverCover(CGSize size, CGFloat radius);
// A tab's glyph in the look's ink; one object per glyph and state.
UIImage *SGRLookGlyph(UIImage *image, BOOL chosen);
// `font` in the look's design, or itself.
UIFont *SGRLookFont(UIFont *font);
// Spotify's white glyph in `view` drawn in `ink`, by a filter on its layer: Encore draws its glyphs in white itself. nil
// takes it off.
void SGRLookInkGlyph(UIView *view, UIColor *ink);
