#import <objc/runtime.h>
#import "AppLook.h"
#import "LookKit.h"

static UIImage *kept(NSString *key, UIImage *(^draw)(void)) {
    static NSCache<NSString *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 60;
    });
    UIImage *image = [cache objectForKey:key];
    if (!image && (image = draw())) [cache setObject:image forKey:key];
    return image;
}

static NSString *sized(NSString *what, CGSize size, CGFloat radius) {
    return [NSString stringWithFormat:@"%@ %.1f %.1f %.1f", what, size.width, size.height, radius];
}

static BOOL empty(CGSize size) { return size.width < 4 || size.height < 4; }

UIImage *SGRLookPlate(CGSize size, CGFloat radius) {
    if (empty(size)) return nil;
    return kept(sized(@"plate", size, radius), ^{ return SGRLookNow().plate(size, radius); });
}

UIImage *SGRLookChosen(CGSize size) {
    if (empty(size)) return nil;
    return kept(sized(@"chosen", size, 0), ^{ return SGRLookNow().chosen(size); });
}

UIImage *SGRLookOverCover(CGSize size, CGFloat radius) {
    UIImage *(^over)(CGSize, CGFloat) = SGRLookNow().overCover;
    if (!over || empty(size)) return nil;
    return kept(sized(@"cover", size, radius), ^{ return over(size, radius); });
}

UIImage *SGRLookGlyph(UIImage *image, BOOL chosen) {
    if (!image) return nil;
    static char kPlainKey, kChosenKey;
    const void *key = chosen ? &kChosenKey : &kPlainKey;
    UIImage *made = objc_getAssociatedObject(image, key);
    if (!made) {
        SGRLook *look = SGRLookNow();
        made = [image imageWithTintColor:chosen ? look.chosenGlyph : look.barInk renderingMode:UIImageRenderingModeAlwaysOriginal];
        objc_setAssociatedObject(image, key, made, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return made;
}

UIFont *SGRLookFont(UIFont *font) { return font; }

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

void SGRLookInkGlyph(UIView *view, UIColor *ink) {
    static char kInkKey;
    if (!view || objc_getAssociatedObject(view, &kInkKey) == ink) return;
    objc_setAssociatedObject(view, &kInkKey, ink, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CAFilter *filter = ink ? [NSClassFromString(@"CAFilter") filterWithType:@"multiplyColor"] : nil;
    [filter setValue:(id)ink.CGColor forKey:@"inputColor"];
    view.layer.filters = filter ? @[filter] : nil;
}
