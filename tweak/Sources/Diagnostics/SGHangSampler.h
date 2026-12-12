// FLEX builds: what the main thread is doing while it is stuck. While a watch is running, an observer on
// the main run loop stamps each of its steps and a background thread sleeps until a stall could begin; once
// the run loop has worked `kThreshold` (120 ms) without a step the main thread is suspended for an instant,
// its stack walked by frame pointers, resumed, and the frames logged as "hang <reason> <n>/<m>" with the
// image and symbol of each, or the address in Spotify's own binary for scripts to symbolicate against its
// symbol table. A long stall is sampled again every 80 ms, up to 12 samples a stall. Nothing is posted to
// main and nothing ticks: with main at rest the thread sleeps on a semaphore that the run loop's next wake
// signals (it used to ping main every 10 ms, some 200 wakeups a second between the two threads).
//
// Threading: start and stop on the main thread. Watches nest; the sampler runs while any is open.
#import <Foundation/Foundation.h>

// Runs the sampler until the matching stop, or for `seconds` when that is above 0 (no stop then).
void SGHangSamplerStart(NSString *reason, NSTimeInterval seconds);
void SGHangSamplerStop(void);
