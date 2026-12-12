#import <mach/mach.h>
#import <mach/mach_time.h>
#import <pthread.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "SGHangSampler.h"

static const double kThreshold = 0.12, kInterval = 0.08;
enum { kMaxFrames = 40, kMaxSamplesPerStall = 12 };
// Return addresses signed by pointer authentication keep their address in the low bits.
static const uintptr_t kAddressMask = 0x0000007FFFFFFFFFull;

static mach_port_t sg_main;
static uintptr_t sg_stackLow, sg_stackHigh;
static atomic_int sg_watches;
// Mach time of the main run loop's last step while it works, 0 while it sleeps: an observer on the main
// run loop writes it, so nothing is posted to main and a main thread at rest wakes no one.
static atomic_uint_fast64_t sg_busy;
static atomic_bool sg_running, sg_parked;
static dispatch_semaphore_t sg_wake;
static NSString *sg_reason;

static double seconds(uint64_t mach) {
    static mach_timebase_info_data_t base;
    if (!base.denom) mach_timebase_info(&base);
    return (double)mach * base.numer / base.denom / 1e9;
}

// Nothing here may allocate or lock: the main thread is suspended and may hold either.
static int walk(uintptr_t frames[kMaxFrames]) {
    int n = 0;
    if (thread_suspend(sg_main) != KERN_SUCCESS) return 0;
    arm_thread_state64_t state;
    mach_msg_type_number_t count = ARM_THREAD_STATE64_COUNT;
    if (thread_get_state(sg_main, ARM_THREAD_STATE64, (thread_state_t)&state, &count) == KERN_SUCCESS) {
        frames[n++] = (uintptr_t)arm_thread_state64_get_pc(state) & kAddressMask;
        frames[n++] = (uintptr_t)arm_thread_state64_get_lr(state) & kAddressMask;
        uintptr_t fp = (uintptr_t)arm_thread_state64_get_fp(state);
        while (fp && n < kMaxFrames && fp >= sg_stackLow && fp + 2 * sizeof(uintptr_t) <= sg_stackHigh && !(fp & 0x7)) {
            uintptr_t next = ((uintptr_t *)fp)[0];
            uintptr_t ret = ((uintptr_t *)fp)[1] & kAddressMask;
            if (ret) frames[n++] = ret;
            if (next <= fp) break;
            fp = next;
        }
    }
    thread_resume(sg_main);
    return n;
}

static NSString *describe(uintptr_t address) {
    Dl_info info;
    if (!dladdr((void *)address, &info) || !info.dli_fname) return [NSString stringWithFormat:@"? 0x%lx", (unsigned long)address];
    const char *slash = strrchr(info.dli_fname, '/');
    NSString *image = @(slash ? slash + 1 : info.dli_fname);
    if ([image isEqualToString:@"Spotify"]) {
        intptr_t slide = 0;
        for (uint32_t i = 0; i < _dyld_image_count(); i++) {
            if (strcmp(_dyld_get_image_name(i), info.dli_fname) == 0) {
                slide = _dyld_get_image_vmaddr_slide(i);
                break;
            }
        }
        return [NSString stringWithFormat:@"Spotify 0x%lx", (unsigned long)(address - slide)];
    }
    if (info.dli_sname && strcmp(info.dli_sname, "<redacted>") != 0) {
        return [NSString stringWithFormat:@"%@ %s+%lu", image, info.dli_sname, (unsigned long)(address - (uintptr_t)info.dli_saddr)];
    }
    return [NSString stringWithFormat:@"%@ +0x%lx", image, (unsigned long)(address - (uintptr_t)info.dli_saddr)];
}

static void logSample(uintptr_t frames[kMaxFrames], int count, double stalled, int index, NSString *reason) {
    NSMutableString *text = [NSMutableString stringWithFormat:@"stalled %.0f ms, sample %d\n", stalled * 1000, index];
    for (int i = 0; i < count; i++) [text appendFormat:@"%@\n", describe(frames[i])];
    SGLogLong([NSString stringWithFormat:@"hang %@", reason], text);
}

static void sleepFor(double seconds) {
    if (seconds > 0) usleep((useconds_t)MIN(seconds * 1e6, 1e6));
}

// Parks until the main run loop wakes to work (or the last watch closes); a stamp written before the park
// was announced is seen by the second look, and a signal sent after it is taken by the wait.
static void park(void) {
    atomic_store(&sg_parked, true);
    if (atomic_load(&sg_busy) || atomic_load(&sg_watches) <= 0) {
        if (atomic_exchange(&sg_parked, false)) return;
    }
    dispatch_semaphore_wait(sg_wake, DISPATCH_TIME_FOREVER);
}

// Wakes only when the main thread has been working without a step for kThreshold, never on a timer of its
// own: at rest it sleeps on the semaphore, and while main works it sleeps to the moment a stall would begin.
static void *watch(void *unused) {
    uint64_t sampledStall = 0;
    int samples = 0;
    double lastSample = 0;
    for (;;) {
    while (atomic_load(&sg_watches) > 0) {
        uint64_t busy = atomic_load(&sg_busy);
        if (!busy) {
            park();
            continue;
        }
        double stalled = seconds(mach_absolute_time() - busy);
        if (stalled < kThreshold) {
            sleepFor(kThreshold - stalled);
            continue;
        }
        if (sampledStall != busy) {
            sampledStall = busy;
            samples = 0;
            lastSample = 0;
        }
        if (samples < kMaxSamplesPerStall && stalled - lastSample >= kInterval) {
            uintptr_t frames[kMaxFrames];
            int count = walk(frames);
            samples++;
            lastSample = stalled;
            if (count) logSample(frames, count, stalled, samples, sg_reason);
        }
        sleepFor(kInterval);
    }
    atomic_store(&sg_running, false);
    // A watch opened while this thread was on its way out finds it still marked running and starts none.
    if (atomic_load(&sg_watches) > 0 && !atomic_exchange(&sg_running, true)) continue;
    break;
    }
    return NULL;
}

// Every step of the main run loop is progress; only its going to sleep clears the stamp. The first step after
// a sleep wakes a parked watcher. The callback runs a few times per run loop pass and does two atomics.
static void observe(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *info) {
    if (atomic_load_explicit(&sg_watches, memory_order_relaxed) <= 0) return;
    if (activity == kCFRunLoopBeforeWaiting) {
        atomic_store(&sg_busy, 0);
        return;
    }
    atomic_store(&sg_busy, mach_absolute_time());
    if (atomic_load_explicit(&sg_parked, memory_order_relaxed) && atomic_exchange(&sg_parked, false)) dispatch_semaphore_signal(sg_wake);
}

void SGHangSamplerStart(NSString *reason, NSTimeInterval duration) {
    if (!NSThread.isMainThread) return;
    if (!sg_main) {
        sg_main = mach_thread_self();
        pthread_t main = pthread_self();
        sg_stackHigh = (uintptr_t)pthread_get_stackaddr_np(main);
        sg_stackLow = sg_stackHigh - pthread_get_stacksize_np(main);
        sg_wake = dispatch_semaphore_create(0);
        CFRunLoopObserverRef observer = CFRunLoopObserverCreate(NULL, kCFRunLoopAllActivities, true, 0, observe, NULL);
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, kCFRunLoopCommonModes);
        CFRelease(observer);
    }
    // Called on main, which is at work: the stamp starts here, not at the observer's next step.
    atomic_store(&sg_busy, mach_absolute_time());
    sg_reason = [reason copy];
    atomic_fetch_add(&sg_watches, 1);
    if (!atomic_exchange(&sg_running, true)) {
        pthread_t thread;
        if (pthread_create(&thread, NULL, watch, NULL) == 0) pthread_detach(thread);
        else atomic_store(&sg_running, false);
        SGLog(@"hang: sampling the main thread (%@)", reason);
    }
    if (duration > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ SGHangSamplerStop(); });
    }
}

void SGHangSamplerStop(void) {
    if (atomic_load(&sg_watches) > 0 && atomic_fetch_sub(&sg_watches, 1) == 1 && atomic_exchange(&sg_parked, false)) {
        dispatch_semaphore_signal(sg_wake);
    }
}
