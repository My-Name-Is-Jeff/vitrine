// Picture in Picture for Spotify's videos (music videos and podcasts), under either look, on until switched off.
//
// Spotify has all of it: its music video player (KubrickSDK) and its podcast one (Betamax) each hand their layer to an
// AVPictureInPictureController that starts by itself as the app goes to the background. The player only has to allow it
// on the surface it shows the video on. On the iPhone it does so where the server's
// ios-feature-nowplaying.picture_in_picture is on for the account, and on the iPad it never does for a music video
// (both seen on 9.2.10 in the simulator, 2026-12-22). The switch answers instead. The now playing bar's surface is left
// as Spotify has it, and a Canvas is not shown on one of these.
#import "Core/SGCore.h"
#import "PlayerSettings.h"

@interface SPTVideoSurfaceImpl : UIView
@property (nonatomic, copy) NSString *identifier;
@end

%hook SPTVideoSurfaceImpl
- (void)setAllowsPictureInPicture:(BOOL)allows {
    if (!SGEnabled(SGKeyPictureInPicture)) allows = NO;
    else if ([self.identifier isEqualToString:@"now-playing-view"]) allows = YES;
    %orig(allows);
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"SPTVideoSurfaceImpl"]);
}
