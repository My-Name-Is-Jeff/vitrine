#import "Core/SGCore.h"
#import "Shared/HeadGestures/HeadGestures.h"
static SGHeadAction nod=SGHeadActionLike, shake=SGHeadActionNext;
SGHeadAction SGHeadGestureAction(SGHeadGesture g) { return g==SGHeadGestureShake?shake:nod; }
void SGSetHeadGestureAction(SGHeadGesture g, SGHeadAction a) { if(g==SGHeadGestureShake) shake=a;else nod=a; }
BOOL SGHeadGesturesAvailable(void) { return NO; }
void SGHeadGesturesSettingsChanged(void) {}
void SGHeadGesturesCue(SGHeadCue cue) {}
void SGHeadGesturesTry(double seconds, void (^done)(SGHeadGesture,BOOL)) { if(done)done(SGHeadGestureNone,NO); }
void SGPresentHeadGesturesTeaching(UIViewController *owner, void (^closed)(void)) { if(closed)closed(); }
