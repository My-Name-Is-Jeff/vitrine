// A whole pack in one ZIP, laid out as upstream's bundle.py puts it in an IPA, inside a folder of any name or none:
//
//     Player/*.json  Lyrics/*.json  LockScreen/*.json   Workshop packages
//     Player/<package id>/<file>                        the images a package's manifest names
//     Fonts/<family>/*.ttf, *.otf, *.txt                fonts and their licenses
#import "Pack.h"
#import "Draft.h"

static const NSUInteger kPackageLimit = 8 << 20, kResourceLimit = 16 << 20, kPackLimit = 512 << 20;

@implementation CloverPack
@end

typedef NSData *(^Read)(void);

static BOOL hidden(NSString *name) {
    for (NSString *part in name.pathComponents) if ([part hasPrefix:@"."]) return YES;
    return NO;
}

static BOOL isPackage(NSString *name) {
    return [name.pathExtension.lowercaseString isEqual:@"json"] && ![name.lastPathComponent isEqual:@"manifest.json"] && !hidden(name);
}

BOOL CloverIsPack(NSData *zip) {
    __block BOOL packages = NO, draft = NO;
    CloverZipEntries(zip, ^(NSString *name, NSUInteger size, Read read) {
        if (isPackage(name)) packages = YES;
        if ([name.lastPathComponent isEqual:@"shader.wgsl"]) draft = YES;
    });
    return packages && !draft;
}

static NSString *plainName(id value) {
    return [value isKindOfClass:NSString.class] && [value length] && [[value lastPathComponent] isEqual:value] &&
        ![value hasPrefix:@"."] ? value : nil;
}

static BOOL save(NSData *data, NSURL *file, NSError **error) {
    return [NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent
                                  withIntermediateDirectories:YES attributes:nil error:error]
        && [data writeToURL:file options:NSDataWritingAtomic error:error];
}

static BOOL move(NSURL *from, NSURL *to, NSError **error) {
    NSFileManager *files = NSFileManager.defaultManager;
    if (![files createDirectoryAtURL:to.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:error])
        return NO;
    [files removeItemAtURL:to error:nil];
    return [files moveItemAtURL:from toURL:to error:error];
}

// Puts one package and its images in the import folder. A string says why the shader cannot be used; error is set when
// the iPhone could not write, which ends the import.
static NSString *install(NSString *name, NSData *data, NSDictionary<NSString *, Read> *resources, NSURL *stage, NSURL *root,
                         CloverPack *pack, NSError **error) {
    NSString *stem = name.lastPathComponent.stringByDeletingPathExtension;
    NSString *folder = name.stringByDeletingLastPathComponent;
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    NSDictionary *body = [json isKindOfClass:NSDictionary.class] && [json[@"shader"] isKindOfClass:NSDictionary.class] ? json[@"shader"] : json;
    NSDictionary *manifest = [body isKindOfClass:NSDictionary.class] && [body[@"manifest"] isKindOfClass:NSDictionary.class] ? body[@"manifest"] : nil;
    NSString *package = plainName(manifest ? body[@"id"] : nil) ?: stem;
    NSURL *images = [stage URLByAppendingPathComponent:package isDirectory:YES], *file = [stage URLByAppendingPathComponent:name.lastPathComponent];
    BOOL hasImages = NO;
    for (NSDictionary *image in [manifest[@"images"] isKindOfClass:NSArray.class] ? manifest[@"images"] : @[]) {
        NSString *picture = plainName([image isKindOfClass:NSDictionary.class] ? image[@"file"] : nil);
        if (!picture) continue; // SGShaderPortRead says what is wrong with it
        for (NSString *place in @[package, stem, @""]) {
            Read read = resources[[[folder stringByAppendingPathComponent:place] stringByAppendingPathComponent:picture]];
            NSData *bytes = read ? read() : nil;
            if (!bytes) continue;
            if (!save(bytes, [images URLByAppendingPathComponent:picture], error)) return nil;
            hasImages = YES;
            break;
        }
    }
    if (!save(data, file, error)) return nil;
    SGPortShader *shader = SGShaderPortRead(file, SGShaderPortSpotPlayer);
    if (!shader || shader.problem) return shader.problem ?: @"This file has no shader in it.";
    // The folder says where a package that names no kind belongs, so that one stays in a folder of that name.
    NSString *destination = @"CloverPackages";
    if (!shader.lockStyle && !shader.linePass && !shader.manifest[@"kind"]) {
        if ([folder.lastPathComponent isEqual:@"Lyrics"]) shader.spot = SGShaderPortSpotLyrics;
        else if ([folder.lastPathComponent isEqual:@"LockScreen"]) shader.spot = SGShaderPortSpotLockScreen;
        else if ([folder.lastPathComponent isEqual:@"TabBar"]) shader.spot = SGShaderPortSpotTabBar;
        if (shader.spot != SGShaderPortSpotPlayer) destination = folder.lastPathComponent;
    }
    if (shader.spot == SGShaderPortSpotTabBar) return @"Clover does not draw tab bar shaders.";
    NSURL *home = [root URLByAppendingPathComponent:destination isDirectory:YES];
    if (hasImages && !move(images, [home URLByAppendingPathComponent:package isDirectory:YES], error)) return nil;
    if (!move(file, [home URLByAppendingPathComponent:SGShaderPortFileName(shader, name.lastPathComponent)], error)) return nil;
    if (shader.spot == SGShaderPortSpotLyrics) pack.lyrics++;
    else if (shader.spot == SGShaderPortSpotLockScreen) pack.lockScreen++;
    else pack.player++;
    return nil;
}

CloverPack *CloverInstallPack(NSData *zip, NSString **problem) {
    NSMutableDictionary<NSString *, Read> *packages = [NSMutableDictionary dictionary], *resources = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *tooLarge = [NSMutableArray array];
    __block unsigned long long total = 0;
    BOOL whole = CloverZipEntries(zip, ^(NSString *name, NSUInteger size, Read read) {
        if (!size || hidden(name)) return;
        BOOL package = isPackage(name);
        if (size > (package ? kPackageLimit : kResourceLimit)) {
            if (package) [tooLarge addObject:name];
            return;
        }
        total += size;
        (package ? packages : resources)[name] = [read copy];
    });
    if (!whole) { *problem = @"The ZIP is damaged. Download it again."; return nil; }
    if (total > kPackLimit) { *problem = @"The pack is larger than 512 MB unpacked."; return nil; }

    NSURL *root = [NSURL fileURLWithPath:SGShaderPortImportDir() isDirectory:YES];
    NSURL *stage = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    CloverPack *pack = [CloverPack new];
    __block NSError *error = nil;
    void (^fail)(NSString *, NSString *) = ^(NSString *name, NSString *why) {
        pack.failed++;
        if (!pack.problem) pack.problem = [NSString stringWithFormat:@"%@: %@", name.lastPathComponent.stringByDeletingPathExtension, why];
    };
    for (NSString *name in tooLarge) fail(name, @"larger than 8 MB.");
    for (NSString *name in [packages.allKeys sortedArrayUsingSelector:@selector(compare:)]) @autoreleasepool {
        NSData *data = packages[name]();
        NSError *writing = nil;
        NSString *why = data ? install(name, data, resources, stage, root, pack, &writing) : @"damaged in the ZIP.";
        if (why) fail(name, why);
        if ((error = writing)) break;
    }
    if (!error) for (NSString *name in resources) @autoreleasepool {
        NSArray<NSString *> *parts = name.pathComponents;
        NSUInteger fonts = [parts indexOfObject:@"Fonts"];
        if (fonts == NSNotFound || ![@[@"ttf", @"otf", @"txt"] containsObject:name.pathExtension.lowercaseString]) continue;
        NSData *data = resources[name]();
        NSError *writing = nil;
        if (data) save(data, [root URLByAppendingPathComponent:
            [NSString pathWithComponents:[parts subarrayWithRange:NSMakeRange(fonts, parts.count - fonts)]]], &writing);
        if ((error = writing)) break;
    }
    [NSFileManager.defaultManager removeItemAtURL:stage error:nil];
    if (error) pack.problem = error.localizedDescription;
    if (pack.player + pack.lyrics + pack.lockScreen) return pack;
    *problem = pack.problem ?: @"The ZIP has no shaders in it.";
    return nil;
}
