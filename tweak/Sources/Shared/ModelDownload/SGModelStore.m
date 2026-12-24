#import "SGModelStore.h"
#import <CommonCrypto/CommonDigest.h>
#import <Network/Network.h>
#import "Core/SGCore.h"

static const int kRetries = 3;
// Room a download leaves on the disk besides itself.
static const long long kSpareSpace = 64ll * 1000 * 1000;

static long long totalBytes(const SGModelFiles *model) {
    long long total = 0;
    for (int i = 0; i < model->count; i++) total += model->files[i].size;
    return total;
}

static long long sizeOf(NSURL *url) {
    return [[NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil][NSFileSize] longLongValue];
}

NSString *SGModelBytes(long long bytes) {
    return [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile];
}

// By size only: the hashes were checked as each came in.
BOOL SGModelFilesIn(NSURL *folder, const SGModelFile *files, int count) {
    for (int i = 0; i < count; i++) {
        if (sizeOf([folder URLByAppendingPathComponent:files[i].path]) != files[i].size) return NO;
    }
    return YES;
}

static long long bytesIn(NSURL *url) {
    long long bytes = sizeOf(url);
    for (NSURL *file in [NSFileManager.defaultManager enumeratorAtURL:url includingPropertiesForKeys:@[NSURLFileSizeKey] options:0 errorHandler:nil]) bytes += sizeOf(file);
    return bytes;
}

BOOL SGModelRemoveFiles(NSArray<NSURL *> *urls, long long *freed) {
    NSFileManager *files = NSFileManager.defaultManager;
    BOOL found = NO;
    for (NSURL *url in urls) {
        if (![files fileExistsAtPath:url.path]) continue;
        found = YES;
        *freed += bytesIn(url);
        [files removeItemAtURL:url error:nil];
    }
    return found;
}

// The file's SHA-256, read a megabyte at a time: a model's weights are too big to read whole.
static NSString *sha256Of(NSURL *url) {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:url error:nil];
    if (!handle) return nil;
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    for (;;) {
        @autoreleasepool {
            NSData *chunk = [handle readDataUpToLength:1 << 20 error:nil];
            if (!chunk.length) break;
            CC_SHA256_Update(&context, chunk.bytes, (CC_LONG)chunk.length);
        }
    }
    [handle closeFile];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &context);
    NSMutableString *hex = [NSMutableString stringWithCapacity:2 * CC_SHA256_DIGEST_LENGTH];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

BOOL SGModelInBackground;

@class SGModelDownload;

// The requests of a store's downloads, over Wi-Fi alone or over any network. iOS keeps a background session by its
// identifier, and one made again while the last is being let go is refused, so each is made once and kept.
@interface SGModelSession : NSObject <NSURLSessionDownloadDelegate>
- (instancetype)initWithIdentifier:(NSString *)identifier overCellular:(BOOL)cellular;
@property (nonatomic, readonly) NSURLSession *session;
@property (nonatomic, readonly) NSOperationQueue *queue;       // the delegate's
@property (atomic, strong) SGModelDownload *download;          // the one that hears of its requests
@property (nonatomic, copy) void (^eventsDone)(void);          // iOS's, main thread
@end

// What the download reads and writes of its store.
@interface SGModelStore ()
@property (nonatomic, readonly) NSString *repo;
@property (nonatomic, strong) SGModelDownload *running;   // while one runs
@property (nonatomic) double progressNow;
@property (nonatomic) BOOL waitingNow, checkingNow;
@property (nonatomic, readwrite) BOOL overCellular;
- (NSInteger)indexOf:(const SGModelFiles *)model;
- (NSURL *)modelFolder:(const SGModelFiles *)model;
- (NSURL *)stagingFolder:(const SGModelFiles *)model;
- (NSURL *)resumeFile:(int)index of:(const SGModelFiles *)model;
- (NSUInteger)removalsOf:(NSInteger)model;
- (SGModelSession *)sessionOverCellular:(BOOL)cellular;
- (void)ended:(SGModelDownload *)download error:(NSString *)error;
- (void)keepPausedBytes;
- (void)announce;
@end

#pragma mark - the download

@interface SGModelDownload : NSObject
@property (nonatomic, strong) SGModelStore *store;
@property (nonatomic, strong) SGModelSession *session;
@property (nonatomic) const SGModelFiles *model;   // the one chosen when it started, or a part of it; a switch stops it
@property (nonatomic) BOOL carriesOn;         // from an earlier launch, whose request may still run
@property (nonatomic) int file;               // the index of the file coming in
@property (nonatomic) long long received;     // its bytes so far
@property (nonatomic, copy) NSString *error;
@property (atomic, strong) NSURLSessionTask *task;   // the one running, so a stop (on the main thread) can keep what it has
@property (atomic) BOOL cancelled;
@end

@implementation SGModelDownload {
    BOOL _resumed;                     // it carries on from resume data
    BOOL _restart;                     // resume data the server no longer takes: the file again from the start
    int _attempts;
    CFAbsoluteTime _reported;
}

- (void)start {
    SGModelSession *session = self.session;
    if (!self.carriesOn) {
        session.download = self;
        [session.queue addOperationWithBlock:^{ [self next]; }];
        return;
    }
    // Known before the session is made: what happened to the request meanwhile is told as soon as it is.
    [self skipFilesHere];
    session.download = self;
    [session.session getAllTasksWithCompletionHandler:^(NSArray<NSURLSessionTask *> *tasks) {
        [self pickUp:tasks];
    }];
}

// The name a file's request keeps through a relaunch.
- (NSString *)name {
    return self.file < self.model->count ? [NSString stringWithFormat:@"%@/%@", self.model->folder, self.model->files[self.file].path] : nil;
}

- (void)pickUp:(NSArray<NSURLSessionTask *> *)tasks {
    if (self.cancelled) {
        for (NSURLSessionTask *task in tasks) [task cancel];
        return;
    }
    // Told of already, and gone on from.
    if (self.task) return;
    // A request that ended while the app was away is listed as well, with its end still to be told. One that runs comes
    // before it: the other was stopped, and this one made after it.
    NSURLSessionTask *found = nil;
    for (NSURLSessionTask *task in tasks) {
        if (![task.taskDescription isEqualToString:self.name]) [task cancel];
        else if (!found || (found.state != NSURLSessionTaskStateRunning && task.state == NSURLSessionTaskStateRunning)) found = task;
    }
    if (!found) {
        [self next];
        return;
    }
    [self take:found];
    self.received = MIN(self.task.countOfBytesReceived, self.model->files[self.file].size);
    SGLog(@"%@: %@ went on without the app, %lld bytes are in", self.store.tag, self.name, self.received);
    [self report];
}

- (void)take:(NSURLSessionTask *)task {
    self.task = task;
    // It may have been carried on from resume data, so an answer that refuses it starts the file over, as there.
    _resumed = YES;
}

// Whether a request is this download's, and not one stopped before it or left by an earlier launch.
- (BOOL)owns:(NSURLSessionTask *)task {
    if (self.cancelled) return NO;
    if (!self.task && self.carriesOn && [task.taskDescription isEqualToString:self.name]) [self take:task];
    return self.task && self.task.taskIdentifier == task.taskIdentifier;
}

// Stopped, the file coming in is kept as resume data for the next download.
- (void)cancel {
    self.cancelled = YES;
    if (![self.task isKindOfClass:NSURLSessionDownloadTask.class]) return;
    NSURL *resume = [self.store resumeFile:self.file of:self.model];
    SGModelStore *store = self.store;
    NSInteger index = [store indexOf:self.model];
    NSUInteger removals = [store removalsOf:index];
    [(NSURLSessionDownloadTask *)self.task cancelByProducingResumeData:^(NSData *data) {
        // On the main thread, where models are removed: a removal since the stop wins, as the resume data would bring
        // back a file of the model it removed.
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL removed = [store removalsOf:index] != removals;
            if (data && !removed) [data writeToURL:resume atomically:YES];
            SGLog(@"%@: the download is stopped%@", self.store.tag, removed ? @", and what came in is dropped with its model" : data ? @", what came in is kept" : @"");
        });
    }];
}

- (void)download:(NSURL *)url resumeData:(NSData *)resume {
    _resumed = resume != nil;
    NSURLSession *session = self.session.session;
    NSURLSessionDownloadTask *task = resume ? [session downloadTaskWithResumeData:resume] : [session downloadTaskWithURL:url];
    task.taskDescription = self.name;
    self.task = task;
    // Stopped since `next` looked: the stop saw no request, or the one before.
    if (self.cancelled) [task cancel];
    else [task resume];
}

- (NSURL *)fileURL {
    return [NSURL URLWithString:[NSString stringWithFormat:@"%@%@/%@", self.store.repo, self.model->folder, self.model->files[self.file].path]];
}

// To the first file not already in the staging folder from an earlier try.
- (void)skipFilesHere {
    while (self.file < self.model->count && sizeOf([[self.store stagingFolder:self.model] URLByAppendingPathComponent:self.model->files[self.file].path]) == self.model->files[self.file].size) self.file++;
}

// The next file to come in, or the move into place.
- (void)next {
    if (self.cancelled) return;
    [self skipFilesHere];
    self.received = 0;
    _attempts = 0;
    [self report];
    if (self.file == self.model->count) {
        [self finish];
        return;
    }
    // The resume data of a stop or a failure is used once: if it fails, the file starts over.
    NSData *resume = [NSData dataWithContentsOfURL:[self.store resumeFile:self.file of:self.model]];
    [NSFileManager.defaultManager removeItemAtURL:[self.store resumeFile:self.file of:self.model] error:nil];
    [self download:[self fileURL] resumeData:resume];
    SGLog(@"%@: downloading %@/%@%@", self.store.tag, self.model->folder, self.model->files[self.file].path, resume ? @", carrying on from the last download" : @"");
}

- (void)finish {
    NSFileManager *files = NSFileManager.defaultManager;
    // Resume data a stop wrote after the next download had already looked for it.
    for (int i = 0; i < self.model->count; i++) [files removeItemAtURL:[self.store resumeFile:i of:self.model] error:nil];
    [files removeItemAtURL:[self.store modelFolder:self.model] error:nil];
    NSError *error;
    BOOL moved = [files moveItemAtURL:[self.store stagingFolder:self.model] toURL:[self.store modelFolder:self.model] error:&error];
    [self endWithError:moved ? nil : [NSString stringWithFormat:@"The download could not be put in place (%@)", error.localizedDescription]];
}

- (void)endWithError:(NSString *)error {
    [self endWithError:error resumeData:nil];
}

// `resume` is what came in of a file given up on, kept for the next download as a stop keeps it.
- (void)endWithError:(NSString *)error resumeData:(NSData *)resume {
    NSURL *resumeFile = [self.store resumeFile:self.file of:self.model];
    if (error) SGLog(@"%@: the download of %@ failed: %@", self.store.tag, self.model->folder, error);
    else SGLog(@"%@: %@ is downloaded and checked", self.store.tag, self.model->folder);
    dispatch_async(dispatch_get_main_queue(), ^{
        // Not once stopped meanwhile: the model may be removed since.
        if (resume && self.store.running == self) {
            [resume writeToURL:resumeFile atomically:YES];
            [self.store keepPausedBytes];
        }
        [self.store ended:self error:error];
    });
}

- (void)report {
    long long done = self.received;
    for (int i = 0; i < self.file && i < self.model->count; i++) done += self.model->files[i].size;
    double progress = (double)done / totalBytes(self.model);
    // A few times a second is enough for the row and the button.
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - _reported < 0.25 && progress < 1) return;
    _reported = now;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.store.progressNow = progress;
        [self.store announce];
    });
}

- (void)wrote:(long long)written {
    self.received = MIN(written, self.model->files[self.file].size);
    // Bytes come in, whatever the network was last said to be.
    if (self.store.waitingNow) dispatch_async(dispatch_get_main_queue(), ^{ self.store.waitingNow = NO; });
    [self report];
}

// The file is checked here, before the session deletes it, and kept in the staging folder if it is the one
// pinned.
- (void)task:(NSURLSessionTask *)task cameInAt:(NSURL *)location {
    SGModelFile file = self.model->files[self.file];
    NSInteger status = [task.response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)task.response).statusCode : 0;
    BOOL answered = status == 200 || status == 206;
    if (!answered && _resumed) {
        // Resume data the server no longer takes, its signed address run out after a day: the file again.
        SGLog(@"%@: the server answered %ld to carrying on %@, so it starts over", self.store.tag, (long)status, file.path);
        _restart = YES;
        return;
    }
    long long size = sizeOf(location);
    BOOL big = file.size > 1000 * 1000;
    if (big) dispatch_async(dispatch_get_main_queue(), ^{ self.store.checkingNow = YES; [self.store announce]; });
    NSString *hash = size == file.size ? sha256Of(location) : nil;
    if (big) dispatch_async(dispatch_get_main_queue(), ^{ self.store.checkingNow = NO; [self.store announce]; });
    SGLog(@"%@: %@ came in, %ld, %lld bytes", self.store.tag, file.path, (long)status, size);
    if (!answered || size != file.size || ![hash isEqualToString:@(file.sha256)]) {
        self.error = !answered ? [NSString stringWithFormat:@"The server answered %ld for %@", (long)status, file.path]
                                 : [NSString stringWithFormat:@"%@ is not the file %@ expects (%lld bytes%@)", file.path, self.store.owner, size, hash ? @", another checksum" : @""];
        return;
    }
    NSURL *target = [[self.store stagingFolder:self.model] URLByAppendingPathComponent:file.path];
    [NSFileManager.defaultManager createDirectoryAtURL:target.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    [NSFileManager.defaultManager removeItemAtURL:target error:nil];
    NSError *error;
    if (![NSFileManager.defaultManager moveItemAtURL:location toURL:target error:&error]) {
        self.error = [NSString stringWithFormat:@"%@ could not be kept (%@)", file.path, error.localizedDescription];
    }
}

- (void)endedWithError:(NSError *)error {
    if (_restart) {
        _restart = NO;
        [self download:[self fileURL] resumeData:nil];
        return;
    }
    if (self.error) {
        NSString *message = self.error;
        self.error = nil;
        [self endWithError:message];
        return;
    }
    if (!error) {
        self.file++;
        [self next];
        return;
    }
    NSData *resume = error.userInfo[NSURLSessionDownloadTaskResumeData];
    if (++_attempts <= kRetries) {
        SGLog(@"%@: %@ stopped (%@), trying again%@", self.store.tag, self.model->files[self.file].path, error.localizedDescription, resume ? @" from where it was" : @"");
        [self download:[self fileURL] resumeData:resume];
        return;
    }
    [self endWithError:error.localizedDescription resumeData:resume];
}

@end

#pragma mark - its session

@implementation SGModelSession {
    NSURLSessionConfiguration *_configuration;
    NSURLSession *_session;
}

- (instancetype)initWithIdentifier:(NSString *)identifier overCellular:(BOOL)cellular {
    if (!(self = [super init])) return nil;
    _configuration = SGModelInBackground ? [NSURLSessionConfiguration backgroundSessionConfigurationWithIdentifier:identifier]
                                         : NSURLSessionConfiguration.defaultSessionConfiguration;
    _configuration.timeoutIntervalForRequest = 60;
    // Offline, a request (a retry too) waits for the network rather than failing at once, as a background one always does; and
    // so it does on cellular or a Low Data Mode network until the user says it may use them: a model can be 210 MB, a lot of a plan.
    _configuration.waitsForConnectivity = YES;
    _configuration.allowsExpensiveNetworkAccess = cellular;
    _configuration.allowsConstrainedNetworkAccess = cellular;
    _queue = [NSOperationQueue new];
    _queue.maxConcurrentOperationCount = 1;
    return self;
}

// Made when first asked for: a background one tells at once what happened while the app was away, to the download it then has.
- (NSURLSession *)session {
    @synchronized (self) {
        if (!_session) _session = [NSURLSession sessionWithConfiguration:_configuration delegate:self delegateQueue:_queue];
        return _session;
    }
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didWriteData:(int64_t)written
 totalBytesWritten:(int64_t)totalWritten totalBytesExpectedToWrite:(int64_t)expected {
    SGModelDownload *download = self.download;
    if ([download owns:task]) [download wrote:totalWritten];
}

// Not of a download stopped as the file came in: keeping it would put back a staging folder a removal may have just taken away.
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didFinishDownloadingToURL:(NSURL *)location {
    SGModelDownload *download = self.download;
    if ([download owns:task]) [download task:task cameInAt:location];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    SGModelDownload *download = self.download;
    if ([download owns:task]) [download endedWithError:error];
}

- (void)URLSessionDidFinishEventsForBackgroundURLSession:(NSURLSession *)session {
    dispatch_async(dispatch_get_main_queue(), ^{
        void (^done)(void) = self.eventsDone;
        self.eventsDone = nil;
        if (!done) return;
        // iOS suspends the app again on it, so after a next model's request, which the main thread has just asked the queue for.
        [self.queue addOperationWithBlock:^{ dispatch_async(dispatch_get_main_queue(), done); }];
    });
}

@end

#pragma mark - the store

@implementation SGModelStore {
    const SGModelFiles *_models;
    NSString *_key, *_error;
    // Removals of each model, main thread: a stopped download's late resume data checks it.
    NSMutableArray<NSNumber *> *_removals;
    // The parts the running download still brings, the one coming in first; what it brings in all, and what it has.
    NSArray<NSNumber *> *_coming;
    long long _runBytes, _runDone;
    // What `urls` and `missing` last found, for this generation and this model.
    NSArray<NSURL *> *_urls;
    NSArray<NSNumber *> *_missing;
    NSMutableSet<NSURL *> *_devTold;
    NSUInteger _knownGeneration;
    NSInteger _knownModel;
    NSMutableDictionary<NSNumber *, SGModelSession *> *_sessions;   // by whether they use cellular
    nw_path_monitor_t _monitor;   // while a download runs
}

static NSURL *folderNamed(NSString *folder) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [[support URLByAppendingPathComponent:@"Vitrine" isDirectory:YES] URLByAppendingPathComponent:folder isDirectory:YES];
}

- (instancetype)initWithModels:(const SGModelFiles *)models count:(NSInteger)count repo:(NSString *)repo folder:(NSString *)folder key:(NSString *)key {
    if (!(self = [super init])) return nil;
    _models = models;
    _count = count;
    _repo = [repo copy];
    _key = [key copy];
    _folder = folderNamed(folder);
    _removals = [NSMutableArray array];
    for (NSInteger i = 0; i < count; i++) [_removals addObject:@0];
    _knownModel = NSNotFound;
    _devTold = [NSMutableSet set];
    _sessions = [NSMutableDictionary dictionary];
    return self;
}

// The app's own bundle id leads: a re-signed Spotify has another, and two installs must not name one session.
static NSString *sessionPrefix(void) {
    return [NSString stringWithFormat:@"%@.vitrine.", NSBundle.mainBundle.bundleIdentifier];
}

- (SGModelSession *)sessionOverCellular:(BOOL)cellular {
    SGModelSession *session = _sessions[@(cellular)];
    if (!session) {
        NSString *identifier = [NSString stringWithFormat:@"%@%@.%@", sessionPrefix(), _folder.lastPathComponent, cellular ? @"any" : @"wifi"];
        session = _sessions[@(cellular)] = [[SGModelSession alloc] initWithIdentifier:identifier overCellular:cellular];
    }
    return session;
}

// The running download, for the launch that picks it up: its model's folder and whether it may use cellular.
static NSURL *noteIn(NSURL *folder) { return [folder URLByAppendingPathComponent:@"downloading.plist"]; }

- (void)noteRunning {
    if (_running) [@{@"model": _running.model->folder, @"cellular": @(_overCellular)} writeToURL:noteIn(_folder) error:nil];
    else [NSFileManager.defaultManager removeItemAtURL:noteIn(_folder) error:nil];
}

- (NSInteger)indexOf:(const SGModelFiles *)model { return model - _models; }
- (NSUInteger)removalsOf:(NSInteger)model { return _removals[(NSUInteger)model].unsignedIntegerValue; }

- (NSArray<NSNumber *> *)partsOf:(NSInteger)model {
    const SGModelFiles *choice = &_models[model];
    if (!choice->partCount) return @[@(model)];
    NSMutableArray<NSNumber *> *parts = [NSMutableArray array];
    for (int i = 0; i < choice->partCount; i++) [parts addObject:@(choice->parts[i])];
    return parts;
}

- (long long)bytesOf:(NSArray<NSNumber *> *)parts {
    long long bytes = 0;
    for (NSNumber *part in parts) bytes += totalBytes(&_models[part.integerValue]);
    return bytes;
}

- (NSURL *)modelFolder:(const SGModelFiles *)model {
    return [_folder URLByAppendingPathComponent:model->folder isDirectory:YES];
}

- (NSURL *)devFolder:(const SGModelFiles *)model {
    return [[_folder URLByAppendingPathComponent:@"dev" isDirectory:YES] URLByAppendingPathComponent:model->folder isDirectory:YES];
}

- (NSURL *)stagingFolder:(const SGModelFiles *)model {
    return [_folder URLByAppendingPathComponent:model->staging isDirectory:YES];
}

// Beside the staging folder: everything in that folder is moved into the model.
- (NSURL *)resumeFile:(int)index of:(const SGModelFiles *)model {
    return [_folder URLByAppendingPathComponent:[NSString stringWithFormat:@"%@-%d.resume", model->staging, index]];
}

- (void)announce {
    [NSNotificationCenter.defaultCenter postNotificationName:self.notification object:nil];
}

- (void)ended:(SGModelDownload *)download error:(NSString *)error {
    if (_running != download) return;
    _running = nil;
    _error = error;
    if (!error) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:download.model->pausedKey];
        if (self.installed) self.installed();
    }
    _generation++;
    // A choice's next missing part.
    _runDone += error ? 0 : totalBytes(download.model);
    _coming = error ? nil : [_coming subarrayWithRange:NSMakeRange(1, _coming.count - 1)];
    if (_coming.count) [self startNext:NO];
    else [self runEnded];
    [self announce];
}

- (NSInteger)chosen {
    NSInteger model = [NSUserDefaults.standardUserDefaults integerForKey:_key];
    return model > 0 && model < _count ? model : 0;
}

- (void)setChosen:(NSInteger)model {
    if (model == self.chosen) return;
    // The model before's download stops, keeping what came in under its own name for when it is chosen again.
    if (_running) [self cancel];
    [NSUserDefaults.standardUserDefaults setInteger:model forKey:_key];
    _error = nil;
    _generation++;
    SGLog(@"%@: %@ is now %@ (%@)", self.tag, self.noun, _models[model].folder,
          self.url ? @"on the iPhone" : self.missing.count < [self partsOf:model].count ? @"partly on the iPhone" : @"not downloaded");
    [self announce];
}

- (BOOL)isComplete:(NSInteger)model {
    for (NSNumber *part in [self partsOf:model]) {
        const SGModelFiles *files = &_models[part.integerValue];
        if (!SGModelFilesIn([self modelFolder:files], files->files, files->count)) return NO;
    }
    return YES;
}

// A model's folder, nil until it is downloaded; reads the disk.
- (NSURL *)folderOf:(NSInteger)index {
    const SGModelFiles *model = &_models[index];
    // FLEX builds only (Diagnostics' SGIsDebugBuild, which the harnesses do not link): a copy of the chosen model
    // put in dev/ by hand, for a model not on Hugging Face yet, neither downloaded nor checked. Core ML crashes
    // the process on a compiled model with a file missing (model.mil, weights/weight.bin; a short file fails
    // cleanly), so a copy cut off halfway is not loaded.
    NSURL *folder = [self devFolder:model];
    int present = 0;
    for (int i = 0; i < model->count; i++) present += sizeOf([folder URLByAppendingPathComponent:model->files[i].path]) > 0;
    BOOL there = present == model->count, flex = NSClassFromString(@"FLEXManager") != nil;
    if (there && flex && ![_devTold containsObject:folder]) SGLog(@"%@: DEV MODEL: %@ is the unchecked copy in %@, not a download (a FLEX build)", self.tag, self.noun, folder.path);
    if (there && !flex) SGLog(@"%@: a dev model is in %@, and only a FLEX build loads it", self.tag, folder.path);
    if (present && !there) SGLog(@"%@: the dev model in %@ has %d of its %d files, so it is not loaded", self.tag, folder.path, present, model->count);
    if (there && flex) {
        [_devTold addObject:folder];
        return folder;
    }
    [_devTold removeObject:folder];
    return [self isComplete:index] ? [self modelFolder:model] : nil;
}

// Checked by size once a launch, and again after a download, a removal or a switch changes it, or the key changes by
// another way (a settings import): a folder not checked could be missing a file, which crashes Core ML.
- (void)look {
    NSInteger index = self.chosen;
    if (_knownGeneration == _generation && _knownModel == index) return;
    _knownGeneration = _generation;
    _knownModel = index;
    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    NSMutableArray<NSNumber *> *missing = [NSMutableArray array];
    for (NSNumber *part in [self partsOf:index]) {
        NSURL *url = [self folderOf:part.integerValue];
        if (url) [urls addObject:url];
        else [missing addObject:part];
    }
    _urls = urls;
    _missing = missing;
}

- (NSArray<NSURL *> *)urls {
    [self look];
    return _missing.count ? nil : _urls;
}

- (NSArray<NSNumber *> *)missing {
    [self look];
    return _missing;
}

- (NSURL *)url { return self.urls.firstObject; }

- (SGModelState)state { return _running ? SGModelDownloading : self.url ? SGModelReady : SGModelMissing; }
- (BOOL)downloading { return _running != nil; }
- (double)progress { return _running ? (_runDone + _progressNow * totalBytes(_running.model)) / _runBytes : self.url ? 1 : 0; }
- (BOOL)waiting { return _running && _waitingNow; }
- (BOOL)checking { return _running && _checkingNow; }
- (NSString *)error { return _error; }
- (NSString *)sizeText { return [self sizeTextOf:self.chosen]; }
- (NSString *)sizeTextOf:(NSInteger)model { return SGModelBytes([self bytesOf:[self partsOf:model]]); }
- (NSString *)downloadText { return _running ? SGModelBytes(_runBytes) : self.url ? self.sizeText : SGModelBytes([self bytesOf:self.missing]); }

- (long long)pausedBytes {
    if (_running) return 0;
    long long bytes = 0;
    for (NSNumber *part in self.missing) bytes += [NSUserDefaults.standardUserDefaults integerForKey:_models[part.integerValue].pausedKey];
    return bytes;
}

- (long long)bytesToCome {
    long long left = 0;
    for (NSNumber *part in self.missing) {
        const SGModelFiles *model = &_models[part.integerValue];
        for (int i = 0; i < model->count; i++) {
            if (sizeOf([[self stagingFolder:model] URLByAppendingPathComponent:model->files[i].path]) != model->files[i].size) left += model->files[i].size;
        }
    }
    return left;
}

- (void)download {
    if (_running || self.url) return;
    // The volume Application Support is on, which the staging folder's parent may not exist on yet.
    NSURL *support = _folder.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent;
    NSNumber *free = [support resourceValuesForKeys:@[NSURLVolumeAvailableCapacityForImportantUsageKey] error:nil][NSURLVolumeAvailableCapacityForImportantUsageKey];
    long long wanted = [self bytesToCome] + kSpareSpace;
    if (free && free.longLongValue < wanted) {
        _error = [NSString stringWithFormat:@"The iPhone has %@ free, and %@ needs %@ more.", SGModelBytes(free.longLongValue), self.noun, SGModelBytes(wanted - free.longLongValue)];
        SGLog(@"%@: the download does not start: %@", self.tag, _error);
        [self announce];
        return;
    }
    _error = nil;
    _coming = self.missing;
    _runBytes = [self bytesOf:_coming];
    _runDone = 0;
    [self startNext:NO];
    [self announce];
}

- (void)startNext:(BOOL)carriesOn {
    _progressNow = 0;
    _running = [SGModelDownload new];
    _running.store = self;
    _running.session = [self sessionOverCellular:_overCellular];
    _running.model = &_models[_coming.firstObject.integerValue];
    _running.carriesOn = carriesOn;
    NSURL *staging = [self stagingFolder:_running.model], *folder = _folder;
    [NSFileManager.defaultManager createDirectoryAtURL:staging withIntermediateDirectories:YES attributes:nil error:nil];
    [folder setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    // Noted before its request is made, so that a launch never finds one it does not know of.
    [self noteRunning];
    [self watchNetwork];
    [_running start];
}

- (void)runEnded {
    [self noteRunning];
    if (_monitor) nw_path_monitor_cancel(_monitor);
    _monitor = nil;
    _waitingNow = NO;
}

// A background session does not say that it waits for a network, so the network is asked.
- (void)watchNetwork {
    if (_monitor) return;
    _monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(_monitor, dispatch_get_main_queue());
    nw_path_monitor_t monitor = _monitor;
    BOOL cellular = _overCellular;
    __weak SGModelStore *weak = self;
    nw_path_monitor_set_update_handler(_monitor, ^(nw_path_t path) {
        SGModelStore *store = weak;
        if (!store || store->_monitor != monitor) return;
        BOOL waiting = nw_path_get_status(path) != nw_path_status_satisfied || (!cellular && (nw_path_is_expensive(path) || nw_path_is_constrained(path)));
        if (waiting == store->_waitingNow) return;
        store->_waitingNow = waiting;
        if (waiting) SGLog(@"%@: the download waits for %@", store.tag, cellular ? @"the network" : @"a network that is not cellular or in Low Data Mode");
        [store announce];
    });
    nw_path_monitor_start(_monitor);
}

- (void)carryOn {
    if (_running) return;
    NSDictionary *note = [NSDictionary dictionaryWithContentsOfURL:noteIn(_folder) error:nil];
    if (!note) return;
    BOOL cellular = [note[@"cellular"] isEqual:@YES];
    BOOL (^noted)(NSNumber *, NSUInteger, BOOL *) = ^BOOL(NSNumber *part, NSUInteger i, BOOL *stop) { return [self->_models[part.integerValue].folder isEqual:note[@"model"]]; };
    NSMutableArray<NSNumber *> *coming = [self.missing mutableCopy];
    if (!coming.count || [[self partsOf:self.chosen] indexOfObjectPassingTest:noted] == NSNotFound) {
        // Another model was chosen meanwhile, by a settings import: its request goes.
        SGLog(@"%@: %@ is no longer wanted, so its download is dropped", self.tag, note[@"model"]);
        [[self sessionOverCellular:cellular].session getAllTasksWithCompletionHandler:^(NSArray<NSURLSessionTask *> *tasks) {
            for (NSURLSessionTask *task in tasks) [task cancel];
        }];
        [self noteRunning];
        return;
    }
    // Not found when the app was closed with that model just in place, before the choice's next one.
    NSUInteger at = [coming indexOfObjectPassingTest:noted];
    if (at != NSNotFound) [coming exchangeObjectAtIndex:0 withObjectAtIndex:at];
    SGLog(@"%@: picking up the download of %@", self.tag, note[@"model"]);
    _overCellular = cellular;
    _coming = coming;
    _runBytes = [self bytesOf:_coming];
    _runDone = 0;
    [self startNext:YES];
    [self announce];
}

- (void)downloadOverCellular {
    if (!_running) {
        _overCellular = YES;
        [self download];
        return;
    }
    if (_overCellular) return;
    // The running download's session forbids cellular: it stops keeping what it has, and starts again in the other.
    [self cancel];
    _overCellular = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self download]; });
}

// How much of the running download is in, for when it carries on.
- (void)keepPausedBytes {
    [NSUserDefaults.standardUserDefaults setInteger:(NSInteger)(_progressNow * totalBytes(_running.model)) forKey:_running.model->pausedKey];
}

- (void)cancel {
    SGModelDownload *download = _running;
    if (download) [self keepPausedBytes];
    [download cancel];
    _running = nil;
    [self runEnded];
    _generation++;
    [self announce];
}

// Everything of a model on the iPhone: the model, its download's folder and resume data, a FLEX build's copy, and what
// the feature adds.
- (NSArray<NSURL *> *)filesOf:(NSInteger)index {
    const SGModelFiles *model = &_models[index];
    NSMutableArray<NSURL *> *urls = [NSMutableArray arrayWithObjects:[self modelFolder:model], [self stagingFolder:model], [self devFolder:model], nil];
    for (int i = 0; i < model->count; i++) [urls addObject:[self resumeFile:i of:model]];
    if (self.more) [urls addObjectsFromArray:self.more(index)];
    return urls;
}

- (void)removeModel:(NSInteger)index {
    _removals[(NSUInteger)index] = @([self removalsOf:index] + 1);
    long long freed = 0;
    SGModelRemoveFiles([self filesOf:index], &freed);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:_models[index].pausedKey];
    SGLog(@"%@: %@ is removed, %@ freed", self.tag, _models[index].folder, SGModelBytes(freed));
    _generation++;
    [self announce];
}

- (void)remove {
    [self cancel];
    for (NSNumber *part in self.url ? [self partsOf:self.chosen] : self.missing) [self removeModel:part.integerValue];
}

// The models with files that are neither the one chosen nor a part of it.
- (NSArray<NSNumber *> *)others {
    NSArray<NSNumber *> *used = [self partsOf:self.chosen];
    NSMutableArray<NSNumber *> *others = [NSMutableArray array];
    for (NSInteger i = 0; i < _count; i++) if (!_models[i].partCount && ![used containsObject:@(i)]) [others addObject:@(i)];
    return others;
}

- (long long)otherBytes {
    long long bytes = 0;
    for (NSNumber *other in self.others) {
        for (NSURL *url in [self filesOf:other.integerValue]) {
            if ([NSFileManager.defaultManager fileExistsAtPath:url.path]) bytes += bytesIn(url);
        }
    }
    return bytes;
}

// No download of them runs: choosing another model stopped it. Every one is counted as removed, on the iPhone or not:
// the resume data of a download just stopped may still be on its way (cancel).
- (void)removeOthers {
    for (NSNumber *other in self.others) [self removeModel:other.integerValue];
}

@end

#pragma mark - across launches

static NSMutableDictionary<NSString *, NSValue *> *registered(void) {
    static NSMutableDictionary *stores;
    if (!stores) stores = [NSMutableDictionary dictionary];
    return stores;
}

typedef SGModelStore *(*StoreMaker)(void);

void SGModelRegister(NSString *folder, StoreMaker store) {
    registered()[folder] = [NSValue valueWithPointer:store];
}

void SGModelCarryOn(void) {
    for (NSString *folder in registered()) {
        if ([NSFileManager.defaultManager fileExistsAtPath:noteIn(folderNamed(folder)).path]) [((StoreMaker)registered()[folder].pointerValue)() carryOn];
    }
}

BOOL SGModelBackgroundEvents(NSString *identifier, void (^done)(void)) {
    if (![identifier hasPrefix:sessionPrefix()]) return NO;
    NSString *name = [identifier substringFromIndex:sessionPrefix().length];
    NSValue *maker = registered()[name.stringByDeletingPathExtension];
    if (!maker) {
        done();
        return YES;
    }
    SGModelStore *store = ((StoreMaker)maker.pointerValue)();
    SGModelSession *session = [store sessionOverCellular:[name.pathExtension isEqualToString:@"any"]];
    SGLog(@"%@: iOS has news of the download", store.tag);
    session.eventsDone = done;
    [store carryOn];
    // With nothing to pick up, the session is made all the same, to hear that it is done.
    [session session];
    return YES;
}
