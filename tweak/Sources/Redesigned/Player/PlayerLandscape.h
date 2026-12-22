// The landscape player's own parts (PlayerLandscape.x). Threading: main thread only.
#import <UIKit/UIKit.h>

// The picture of the playing track along the screen's leading edge, from the top to the bottom, dissolving into
// what is behind it at its trailing end (PlayerLandscapeCover.m): the animated artwork's clip while the player has
// one, else the cover.
@interface SGRLandscapeCover : UIView
// How wide the picture is drawn. It reaches SGRLandscapeCoverReach of this as it dissolves, which is how wide the
// view is to be.
@property (nonatomic) CGFloat pictureWidth;
// Takes the picture or the clip there is now, the new one fading in over the last with `animated`.
- (void)refresh:(BOOL)animated;
@end
extern const CGFloat SGRLandscapeCoverReach;

// A progress bar with the time played and the time left under it (PlayerScrubber.m). A finger anywhere on it moves
// it by as much as the finger moves, from where it was, as the volume row does.
@interface SGRPlayerScrubber : UIControl
// Both in seconds. While a finger is on the bar, and until the player has caught up with where it let go, the
// position given is left aside.
- (void)showPosition:(double)position duration:(double)duration;
@property (nonatomic, copy) void (^seeked)(double seconds);
@end

// "3:07", "1:02:03".
NSString *SGRPlayerTimeText(double seconds);
