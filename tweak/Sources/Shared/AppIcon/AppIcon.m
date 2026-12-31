#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "AppIcon.h"

// The names Info.plist declares, sorted, so the list reads the same each time.
static NSArray<NSString *> *iconNames(void) {
    NSDictionary *icons = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleIcons"];
    NSDictionary *alternates = [icons isKindOfClass:NSDictionary.class] ? icons[@"CFBundleAlternateIcons"] : nil;
    if (![alternates isKindOfClass:NSDictionary.class]) return @[];
    return [alternates.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

static NSString *label(NSString *name) {
    return name ? [name stringByReplacingOccurrencesOfString:@"_" withString:@" "] : @"Default";
}

// The icon as its card shows it, nil for one that has no file. add-icons.sh puts an icon's files beside Info.plist
// under its name. The card rounds it.
static UIImage *picture(NSString *name, CGSize size) {
    if (!name) {
        NSDictionary *primary = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleIcons"][@"CFBundlePrimaryIcon"];
        name = [primary[@"CFBundleIconFiles"] lastObject];
    }
    UIImage *icon = name ? [UIImage imageNamed:name] : nil;
    if (!icon) return nil;
    CGRect box = (CGRect){CGPointZero, size};
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.blackColor setFill];   // what iOS puts under an icon that is transparent
        UIRectFill(box);
        [icon drawInRect:box];
    }];
}

// A single larger icon in an original wallpaper sample. It has no interaction; the real picker below
// remains the only control that asks iOS to change an icon.
@implementation SGAppIconPreview {
    NSString *_name;
    BOOL _chosen, _loaded;
    CAGradientLayer *_wallpaper;
    UIImageView *_icon;
    UILabel *_label;
    UIView *_neighbors[4];
}

- (instancetype)init {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.layer.cornerRadius = 16;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;   // the selected name and card are exposed by the picker
    self.accessibilityIdentifier = @"app-icon-home-preview";

    _wallpaper = [CAGradientLayer layer];
    _wallpaper.colors = @[(id)SGColorRGB(0x263957).CGColor, (id)SGColorRGB(0x7178A2).CGColor, (id)SGColorRGB(0x304A68).CGColor];
    _wallpaper.startPoint = CGPointMake(0.1, 0);
    _wallpaper.endPoint = CGPointMake(0.9, 1);
    [_wallpaper removeAllAnimations];
    _wallpaper.actions = @{@"position": NSNull.null, @"bounds": NSNull.null};
    [self.layer addSublayer:_wallpaper];

    for (NSUInteger i = 0; i < 4; i++) {
        UIView *tile = [UIView new];
        tile.backgroundColor = [UIColor colorWithWhite:1 alpha:i % 2 ? 0.13 : 0.2];
        tile.layer.cornerCurve = kCACornerCurveContinuous;
        tile.layer.cornerRadius = 10;
        [self addSubview:tile];
        _neighbors[i] = tile;
    }
    _icon = [UIImageView new];
    _icon.layer.cornerRadius = 15;
    _icon.layer.cornerCurve = kCACornerCurveContinuous;
    _icon.clipsToBounds = YES;
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    _icon.backgroundColor = UIColor.blackColor;
    _icon.tintColor = UIColor.whiteColor;
    _icon.accessibilityIdentifier = @"app-icon-home-image";
    [self addSubview:_icon];

    _label = [UILabel new];
    _label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    _label.textColor = UIColor.whiteColor;
    _label.textAlignment = NSTextAlignmentCenter;
    _label.adjustsFontSizeToFitWidth = YES;
    _label.minimumScaleFactor = 0.7;
    _label.accessibilityIdentifier = @"app-icon-home-name";
    [self addSubview:_label];
    return self;
}

- (void)showIcon:(NSString *)name {
    if (_chosen && (_name == name || [_name isEqualToString:name])) return;
    _chosen = YES;
    _name = [name copy];
    _label.text = SGL(label(name));
    _loaded = NO;
    _icon.image = nil;
    if (self.window) [self loadIcon];
}

- (void)loadIcon {
    if (_loaded || !_chosen) return;
    _loaded = YES;
    UIImage *icon = picture(_name, CGSizeMake(68, 68));
    _icon.image = icon ?: [UIImage systemImageNamed:@"app" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:32 weight:UIImageSymbolWeightLight]];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self loadIcon];
}

- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(size.width, 116); }

- (void)layoutSubviews {
    [super layoutSubviews];
    _wallpaper.frame = self.bounds;
    CGFloat width = self.bounds.size.width, mid = width / 2;
    _icon.frame = CGRectMake(mid - 34, 12, 68, 68);
    _label.frame = CGRectMake(8, 84, MAX(1, width - 16), 24);
    BOOL mirrored = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    for (NSUInteger i = 0; i < 4; i++) {
        // Abstract neighboring tiles, not another app's icons. Suppress the outside pair on a small column.
        CGFloat offset = i < 2 ? -64.0 - (CGFloat)i * 44 : 64.0 + (CGFloat)(i - 2) * 44;
        if (mirrored) offset = -offset;
        CGFloat x = mid + offset - 19;
        _neighbors[i].hidden = x < 8 || x + 38 > width - 8;
        _neighbors[i].frame = CGRectMake(x, 27, 38, 38);
    }
}
@end

// iOS answers with the old icon until it has set the new one, so the ring goes by the card tapped until then. Main thread only.
static NSInteger asked = NSNotFound;
static NSUInteger asks;

static void setIcon(NSString *icon, NSInteger index, void (^finished)(void)) {
    asked = index;
    NSUInteger ask = ++asks;
    [UIApplication.sharedApplication setAlternateIconName:icon completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ask != asks) return;
            asked = NSNotFound;
            if (finished) finished();
        });
        if (!error) return;   // iOS says so itself when it worked
        SGLog(@"app icon: %@ not set: %@", label(icon), SGErrorCode(error));
        // A re-signed install, or a call while the app is not frontmost, can be refused; without
        // a word the row looks broken. The handler can run off the main thread.
        dispatch_async(dispatch_get_main_queue(), ^{
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"The Icon Did Not Change")
                                                                           message:SGL(@"iOS did not let Spotify change the icon. Open Spotify from the Home Screen, then try again.")
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"OK") style:UIAlertActionStyleCancel handler:nil]];
            SGPresentDark(alert);
            [SGTopController() presentViewController:alert animated:YES completion:nil];
        });
    }];
}

SGModRow *SGAppIconRow(void) {
    NSArray<NSString *> *names = iconNames();
    if (!names.count || !UIApplication.sharedApplication.supportsAlternateIcons) return nil;
    NSMutableArray<NSString *> *choices = [NSMutableArray arrayWithObject:label(nil)];
    for (NSString *name in names) [choices addObject:label(name)];
    NSString *(^nameAt)(NSInteger) = ^NSString *(NSInteger index) {
        return index > 0 && index <= (NSInteger)names.count ? names[(NSUInteger)index - 1] : nil;
    };
    NSString *(^currentName)(void) = ^NSString *{
        return asked != NSNotFound ? nameAt(asked) : UIApplication.sharedApplication.alternateIconName;
    };
    SGAppIconPreview *preview = [SGAppIconPreview new];
    [preview showIcon:currentName()];
    __weak SGAppIconPreview *weakPreview = preview;
    SGModRow *row = SGPictureRow(@"App icon", choices, ^NSInteger {
        NSString *current = currentName();
        if (!current) return 0;
        NSUInteger at = [names indexOfObject:current];
        return at == NSNotFound ? -1 : (NSInteger)at + 1;   // no ring for one the IPA no longer carries
    }, ^(NSInteger index) {
        [weakPreview showIcon:nameAt(index)];
        // Once iOS answers, use its confirmed name. A refused change restores the prior sample.
        setIcon(nameAt(index), index, ^{ [weakPreview showIcon:currentName()]; });
    }, ^UIImage *(NSInteger index, CGSize size) { return picture(nameAt(index), size); });
    row.preview = preview;
    row.value = ^NSString *{ return SGL(label(currentName())); };
    row.iconPictures = YES;
    row.slowPicture = YES;   // an IPA can carry dozens
    return SGAppliesAtOnce(row);
}
