#import "Core/SGCore.h"
#import "Core/SGUIMode.h"
#import "Settings/SGModPage.h"
#import "AppLook.h"
#import "LookTextures.h"

@interface SGRLook ()
@property (nonatomic) SGRLookKind kind;
@property (nonatomic) UIColor *ink, *dimInk, *shelfDim, *ground, *barInk, *barDim, *chosenGlyph, *chosenInk;
@property (nonatomic) BOOL light;
@property (nonatomic, copy) UIColor *(^tile)(UIColor *color);
@property (nonatomic, copy) UIImage *(^backdrop)(CGSize page, BOOL home);
@property (nonatomic, copy) CGFloat (^travel)(CGSize page);
@property (nonatomic, copy) UIImage *(^overCover)(CGSize size, CGFloat radius);
@property (nonatomic, copy) UIImage *(^plate)(CGSize size, CGFloat radius);
@property (nonatomic, copy) UIImage *(^chosen)(CGSize size);
@property (nonatomic, copy) UIImage *(^playDisc)(CGFloat side);
@end

@implementation SGRLook
@end

static UIColor *rgb(NSInteger value) { return SGColorRGB(value); }

static SGRLook *glossy(BOOL night) {
    SGRLook *look = [SGRLook new];
    look.kind = night ? SGRLookGlossyNight : SGRLookGlossyDay;
    look.ink = night ? nil : rgb(0x08233F);
    look.dimInk = rgb(night ? 0xDCE8F2 : 0x0E2D4B);
    look.shelfDim = rgb(night ? 0xDCE8F2 : 0xF0F9FF);
    look.light = !night;
    if (!night) look.tile = ^UIColor *(UIColor *color) {
        CGFloat r = 0, g = 0, b = 0;
        [color getRed:&r green:&g blue:&b alpha:NULL];
        return [UIColor colorWithRed:0.76 + 0.24 * r green:0.76 + 0.24 * g blue:0.78 + 0.22 * b alpha:1];
    };
    look.ground = rgb(night ? 0x0C2136 : 0x4FB9E6);
    CGFloat (^horizon)(CGSize) = ^CGFloat(CGSize page) { return round(page.height * 0.392); };
    // Down to where only water is left.
    CGFloat (^travel)(CGSize) = ^CGFloat(CGSize page) { return round(horizon(page) + page.width * 0.12); };
    look.travel = travel;
    look.backdrop = ^UIImage *(CGSize page, BOOL home) {
        return SGRTextureBay(CGSizeMake(page.width, page.height + (home ? travel(page) : 0)), horizon(page), night, home);
    };
    look.overCover = ^UIImage *(CGSize size, CGFloat radius) { return SGRTextureGlossCover(size, radius); };
    look.plate = ^UIImage *(CGSize size, CGFloat radius) { return SGRTextureGlossPlate(size, radius, night); };
    look.chosen = ^UIImage *(CGSize size) { return SGRTextureGlossChosen(size, night); };
    look.barInk = night ? UIColor.whiteColor : rgb(0x0B2740);
    look.barDim = night ? rgb(0xB4C6D8) : rgb(0x47637D);
    look.chosenGlyph = night ? rgb(0x04121F) : rgb(0x0B2740);
    look.chosenInk = look.barInk;
    look.playDisc = ^UIImage *(CGFloat side) { return SGRTextureGlossDisc(side); };
    return look;
}

SGRLook *SGRLookOfKind(SGRLookKind kind) {
    switch (kind) {
        case SGRLookGlossyDay: return glossy(NO);
        case SGRLookGlossyNight: return glossy(YES);
        default: return nil;
    }
}

SGRLook *SGRLookNow(void) {
    static SGRLook *look;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (SGRedesignedUI()) look = SGRLookOfKind((SGRLookKind)SGInt(SGRKeyLook, SGRLookStandard));
    });
    return look;
}
