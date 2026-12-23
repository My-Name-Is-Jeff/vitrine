#import <UIKit/UIKit.h>

// The app delegate's answer to which way a window may turn. The first answer that is not 0 stands, and Spotify's own
// answer (portrait on a phone) when there is none. Main thread.
void SGRAnswerOrientations(UIInterfaceOrientationMask (^answer)(UIWindow *window));
