#import <UIKit/UIKit.h>

// The app delegate's answer to which way a window may turn; 0 leaves the window Spotify's own answer (portrait on a phone).
// Called once in a launch: by Pages/AppLandscape.x when the whole app turns, else by the landscape player. Main thread.
void SGRAnswerOrientations(UIInterfaceOrientationMask (^answer)(UIWindow *window));
