#import "SGROrientation.h"
#import <objc/runtime.h>
#import "Core/SGCore.h"

static NSMutableArray<UIInterfaceOrientationMask (^)(UIWindow *)> *sg_answers;
static UIInterfaceOrientationMask (*sg_origOrientations)(id, SEL, UIApplication *, UIWindow *);

static UIInterfaceOrientationMask orientationsFor(id self, SEL _cmd, UIApplication *application, UIWindow *window) {
    for (UIInterfaceOrientationMask (^answer)(UIWindow *) in sg_answers) {
        UIInterfaceOrientationMask mask = answer(window);
        if (mask) return mask;
    }
    return sg_origOrientations ? sg_origOrientations(self, _cmd, application, window) : UIInterfaceOrientationMaskPortrait;
}

void SGRAnswerOrientations(UIInterfaceOrientationMask (^answer)(UIWindow *)) {
    if (sg_answers) {
        [sg_answers addObject:answer];
        return;
    }
    sg_answers = [NSMutableArray arrayWithObject:answer];
    Class delegate = [UIApplication.sharedApplication.delegate class];
    SEL selector = @selector(application:supportedInterfaceOrientationsForWindow:);
    Method method = class_getInstanceMethod(delegate, selector);
    if (method) sg_origOrientations = (void *)method_setImplementation(method, (IMP)orientationsFor);
    else class_addMethod(delegate, selector, (IMP)orientationsFor, "Q@:@@");
    SGLog(@"redesign: orientation answers for %@ (%@)", NSStringFromClass(delegate), method ? @"its own answer kept" : @"portrait otherwise");
}
