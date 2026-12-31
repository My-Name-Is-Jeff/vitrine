#import <UIKit/UIKit.h>

// The app delegate's answer to which way a window may turn; 0 leaves the window Spotify's own answer (portrait on a phone).
// Called once in a launch: by Pages/AppLandscape.x when the whole app turns, else by the landscape player. Main thread.
void SGRAnswerOrientations(UIInterfaceOrientationMask (^answer)(UIWindow *window));

// The ordinary native now-playing presentation is allowed to stay on its current side while its landscape
// replacement takes over. Only its own presentation (not a sheet on top of it) can claim the handoff.
BOOL SGRNativePlayerKeepsSide(UIWindow *window);
BOOL SGRNativePlayerPresentation(UIViewController *controller);

// The app's lists go back to where they were when the player opened (Pages/AppLandscape.x). Nothing while the app doesn't turn.
void SGRAppPlaceUnderPlayer(void);

// Whether `window` is the sideways player's (Player/PlayerLandscape.x).
BOOL SGRIsLandscapePlayer(UIWindow *window);
