// The files are in Application Support/Vitrine/Logos (SGRLogoPicture.h), named by the id; artists and albums share the
// folder and the settings, as Spotify's ids do not repeat between them.
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "SGRLogoEditor.h"
#import "SGRLogoMotion.h"

static SGRLogoFiles *filesOf(NSString *itemID) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [[SGRLogoFiles alloc] initWithFolder:[support URLByAppendingPathComponent:@"Vitrine/Logos" isDirectory:YES] name:itemID];
}

BOOL SGRHasLogo(NSString *itemID) {
    return [NSFileManager.defaultManager fileExistsAtPath:filesOf(itemID).picture.path];
}

#pragma mark - the looks

static NSString *const kLooksKey = @"spotifyglass.redesign.logo.looks";
// The ids a version before the editor drew in white; one of them with no look of its own still is.
static NSString *const kWhiteKey = @"spotifyglass.redesign.artist.logo.white";

static SGRLogoLook lookOf(NSString *itemID) {
    NSDictionary *stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:kLooksKey][itemID];
    SGRLogoLook look = SGRLogoLookFrom(stored);
    if (!stored && [SGArray(kWhiteKey) containsObject:itemID]) look.color = 0xFFFFFF;
    return look;
}

// nil forgets it.
static void setLook(NSString *itemID, NSDictionary *look) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *looks = [[store dictionaryForKey:kLooksKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    looks[itemID] = look.count ? look : nil;
    [store setObject:looks.count ? looks : nil forKey:kLooksKey];
    NSArray *white = SGArray(kWhiteKey);
    if ([white containsObject:itemID]) {
        NSMutableArray *others = [white mutableCopy];
        [others removeObject:itemID];
        [store setObject:others.count ? others : nil forKey:kWhiteKey];
    }
    SGPrefsChanged();
}

#pragma mark - in the header

void SGRLoadLogo(NSString *itemID, void (^done)(SGRLogo *logo)) {
    SGRLogoFiles *files = filesOf(itemID);
    SGRLogoLook look = lookOf(itemID);
    UIColor *accent = SGRAccent();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SGRLogo *logo = SGRLogoMake(files, look, accent);
        dispatch_async(dispatch_get_main_queue(), ^{ done(logo); });
    });
}

void SGRShowLogo(SGRHeaderInfo *info, SGRLogo *logo) {
    if (!info) return;
    if (!logo) {
        // The image view is made for a first logo; without one there is nothing to stop.
        if ([info.titleView isKindOfClass:UIImageView.class]) SGRPlayLogo(info.titleImageView, nil, nil);
        return [info showTitleImage:nil];
    }
    info.titleImageScale = logo.size;
    info.titleImagePlace = logo.place;
    [info showTitleImage:logo.still];
    SGRPlayLogo(info.titleImageView, logo.frames, logo.still);
}

#pragma mark - picking

// The one editor there is at a time, and what a pick on its way is for: a later pick, or its editor closed, drops it.
static __weak UIViewController *sg_editor;

static void edit(NSString *itemID, SGRHeaderInfo *info, SGRLogoFiles *files, SGRLogoLook look, void (^closed)(SGRLogoLook, BOOL)) {
    sg_editor = SGRPresentLogoEditor(info, files, look, closed);
}

// Reads the picked file into files of its own, in the temporary folder, with the editor already up and waiting for them.
// The logo there is stays until the editor's checkmark.
static void take(NSURL *picked, NSString *itemID, SGRHeaderInfo *info, void (^changed)(void)) {
    NSURL *folder = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES] URLByAppendingPathComponent:@"VitrineLogo" isDirectory:YES];
    SGRLogoFiles *files = [[SGRLogoFiles alloc] initWithFolder:folder name:NSUUID.UUID.UUIDString];
    __block BOOL closed = NO;   // main thread; read off it between frames, where a late answer costs one frame
    edit(itemID, info, nil, SGRLogoPlainLook, ^(SGRLogoLook look, BOOL keep) {
        closed = YES;
        if (keep && [files moveTo:filesOf(itemID)]) setLook(itemID, SGRLogoLookStored(look));
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [files remove]; });
        changed();
    });
    __weak UIViewController *editor = sg_editor;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SGRLogoFault fault = SGRLogoImport(picked, files, ^BOOL { return closed; });
        [NSFileManager.defaultManager removeItemAtURL:picked error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (closed) return [files remove];
            SGRLogoEditorTake(editor, fault ? nil : files, fault == SGRLogoFaultTooLarge
                ? SGL(@"This picture is too large, or moves for too long. Pick a smaller or a shorter one.")
                : SGL(@"This file could not be read as a picture. Pick another one."));
        });
    });
}

@interface SGRLogoPicker : NSObject <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property (nonatomic, copy) void (^picked)(NSURL *file);   // a copy that is the receiver's to remove
@end

@implementation SGRLogoPicker

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (!provider) return;
    // The first type is the file's own; asked for any picture, Photos may hand over a still copy.
    NSString *type = UTTypeImage.identifier;
    for (NSString *each in provider.registeredTypeIdentifiers) {
        if (![[UTType typeWithIdentifier:each] conformsToType:UTTypeImage]) continue;
        type = each;
        break;
    }
    void (^picked)(NSURL *) = self.picked;
    [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *file, NSError *error) {
        // The file is there only inside this handler.
        NSURL *own = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        if (!file || ![NSFileManager.defaultManager copyItemAtURL:file toURL:own error:nil]) {
            SGLog(@"redesign logo: pick not read: %@ %ld", error.domain, (long)error.code);
            dispatch_async(dispatch_get_main_queue(), ^{
                SGShowNotice(nil, SGL(@"Picture not used"), SGL(@"This file could not be read as a picture. Pick another one."));
            });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ picked(own); });
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.firstObject) self.picked(urls.firstObject);
}

@end

static void pick(BOOL fromFiles, void (^picked)(NSURL *file)) {
    static SGRLogoPicker *delegate;
    if (!delegate) delegate = [SGRLogoPicker new];
    delegate.picked = picked;
    UIViewController *controller;
    if (fromFiles) {
        UIDocumentPickerViewController *documents = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
        documents.delegate = delegate;
        controller = documents;
    } else {
        PHPickerConfiguration *configuration = [PHPickerConfiguration new];
        configuration.filter = PHPickerFilter.imagesFilter;
        configuration.selectionLimit = 1;
        configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
        PHPickerViewController *photos = [[PHPickerViewController alloc] initWithConfiguration:configuration];
        photos.delegate = delegate;
        controller = photos;
    }
    SGPresentDark(controller);
    SGPresentAfterMenu(controller);
}

UIMenu *SGRLogoMenu(NSString *itemID, SGRHeaderInfo *info, void (^changed)(void)) {
    if (sg_editor) return nil;
    __weak SGRHeaderInfo *weakInfo = info;
    void (^picked)(NSURL *) = ^(NSURL *file) { take(file, itemID, weakInfo, changed); };
    NSMutableArray<UIMenuElement *> *actions = [NSMutableArray array];
    BOOL has = SGRHasLogo(itemID);
    if (has) {
        [actions addObject:[UIAction actionWithTitle:SGL(@"Edit logo") image:[UIImage systemImageNamed:@"slider.horizontal.3"] identifier:nil handler:^(UIAction *action) {
            edit(itemID, weakInfo, filesOf(itemID), lookOf(itemID), ^(SGRLogoLook look, BOOL keep) {
                if (keep) setLook(itemID, SGRLogoLookStored(look));
                changed();
            });
        }]];
    }
    [actions addObject:[UIAction actionWithTitle:SGL(@"Choose logo") image:[UIImage systemImageNamed:@"photo"] identifier:nil
                                         handler:^(UIAction *action) { pick(NO, picked); }]];
    [actions addObject:[UIAction actionWithTitle:SGL(@"Choose logo from Files") image:[UIImage systemImageNamed:@"folder"] identifier:nil
                                         handler:^(UIAction *action) { pick(YES, picked); }]];
    if (has) {
        UIAction *remove = [UIAction actionWithTitle:SGL(@"Remove logo") image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *action) {
            [filesOf(itemID) remove];
            setLook(itemID, nil);
            changed();
        }];
        remove.attributes = UIMenuElementAttributesDestructive;
        [actions addObject:remove];
    }
    return [UIMenu menuWithChildren:actions];
}
