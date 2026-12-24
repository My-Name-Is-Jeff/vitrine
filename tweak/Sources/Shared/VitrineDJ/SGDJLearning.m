#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "SGDJLearning.h"

static SGDJNotebook *sHistory;
static SGDJTaste *sTaste;
static NSMutableArray<SGDJNote *> *sSince;               // written down while the file was read
static NSMutableArray<dispatch_block_t> *sReady;
static NSString *sOutput;

NSString *SGDJOutput(void) { return sOutput; }
SGDJTaste *SGDJTasteNow(void) { return sTaste; }
NSDictionary<NSString *, NSDictionary *> *SGDJTold(void) { return SGDJKept()[@"told"] ?: @{}; }

static SGDJTaste *made(NSDictionary *kept, NSArray<SGDJNote *> *notes) {
    SGDJTaste *taste = [[SGDJTaste alloc] initWithTold:kept[@"told"] forgot:kept[@"forgot"]];
    for (SGDJNote *note in notes) [taste take:note];
    return taste;
}

static void readOutput(void) {
    NSString *output = AVAudioSession.sharedInstance.currentRoute.outputs.firstObject.portType;
    dispatch_async(dispatch_get_main_queue(), ^{ sOutput = output; });
}

void SGDJLearningBegin(void (^ready)(void)) {
    if (sTaste) { if (ready) ready(); return; }
    if (ready) [sReady = sReady ?: [NSMutableArray array] addObject:ready];
    if (sHistory) return;
    NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    sHistory = [[SGDJNotebook alloc] initWithPath:[support stringByAppendingPathComponent:@"Vitrine/DJ.tsv"]];
    sSince = [NSMutableArray array];
    NSDictionary *kept = SGDJKept();
    [sHistory read:^id(NSArray<SGDJNote *> *notes) {
        SGLog(@"vitrine dj: learned from %lu lines", (unsigned long)notes.count);
        return made(kept, notes);
    } then:^(SGDJTaste *taste) {
        if (!sTaste) sTaste = taste;   // else all of it was forgotten meanwhile
        for (SGDJNote *note in sSince) [sTaste take:note];
        sSince = nil;
        NSArray<dispatch_block_t> *waiting = sReady;
        sReady = nil;
        for (dispatch_block_t one in waiting) one();
    }];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ readOutput(); });
    // On the thread that posts it, which is not the main one.
    [NSNotificationCenter.defaultCenter addObserverForName:AVAudioSessionRouteChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) { readOutput(); }];
}

void SGDJLearn(SGDJNote *note) {
    if (!SGEnabled(SGKeyVitrineDJLearns) || !sHistory) return;
    [sHistory add:note];
    if (sSince) [sSince addObject:note];
    else [sTaste take:note];
}

void SGDJTell(NSString *subject, NSString *name, SGDJWord word) {
    NSDictionary *told = SGDJToldAlso(SGDJTold(), subject, name, word, NSDate.date.timeIntervalSince1970);
    sTaste.told = told;
    SGDJKeep(@{@"told": told});
}

void SGDJForget(NSString *subject) {
    double now = NSDate.date.timeIntervalSince1970;
    NSMutableDictionary *forgot = [NSMutableDictionary dictionaryWithDictionary:SGDJKept()[@"forgot"]];
    forgot[subject] = @(now);
    SGDJKeep(@{@"forgot": forgot});
    [sTaste forget:subject at:now];
    SGDJTell(subject, nil, SGDJWordNone);
}

// The songs played lately stay known, or they would all come again.
void SGDJForgetAll(void) {
    [sHistory erase];
    sTaste = [[SGDJTaste alloc] initWithTold:nil forgot:nil];
    if (sSince) sSince = [NSMutableArray array];
    SGDJKeep(@{@"told": NSNull.null, @"forgot": NSNull.null, @"taste": NSNull.null, @"taps": NSNull.null});
}

void SGDJLearningFlush(void) { [sHistory flush]; }
