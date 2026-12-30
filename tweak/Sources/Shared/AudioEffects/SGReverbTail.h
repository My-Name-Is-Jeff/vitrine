// Reverb-tail policy and render-side meter. No locks, allocations or scheduling.
// Only the logically paused output runs this; normal playback is untouched.
#pragma once
#include <math.h>
#include <stdbool.h>
#include <stdint.h>

// RT60 describes relative -60 dB decay, not silence. Budget for approximately
// -110 dB of decay, reflection time, the DSP FIFO, release and hardware drain.
#define SGReverbTailMaximumSeconds 14.0
#define SGReverbTailFadeSeconds 0.55
#define SGReverbTailDrainSeconds 0.15
#define SGReverbTailQuietSeconds 0.60
#define SGReverbTailQuietPeak 0.00001f // -100 dBFS peak, both channels
// The wall-clock deadline normally already has a silent slice. If a render
// arrived late, let it finish draining before the final bounded fallback.
#define SGReverbTailDeadlineGraceSeconds 0.25

static inline double SGReverbTailBudget(double rt60, double reflectionDelay) {
    return fmin(SGReverbTailMaximumSeconds, (11.0/6.0) * rt60 + reflectionDelay + 0.85);
}

typedef struct {
    double quietSeconds, releaseSeconds, zeroSeconds;
    float gain;
    bool releasing, deadlineFading;
} SGReverbTailMeter;

static inline void SGReverbTailResetMeter(SGReverbTailMeter *meter) {
    *meter = (SGReverbTailMeter){.gain=1};
}

static inline float SGReverbTailCosine(double remaining) {
    if (remaining <= 0) return 0;
    if (remaining >= SGReverbTailFadeSeconds) return 1;
    return (float)(0.5 - 0.5*cos(3.14159265358979323846 * remaining / SGReverbTailFadeSeconds));
}

// Reach zero before the deadline, allowing silent rendered frames to drain.
static inline float SGReverbTailTargetGain(double elapsed, double limit) {
    return SGReverbTailCosine(limit - fmin(SGReverbTailDrainSeconds, limit*0.25) - elapsed);
}

// Measure the unfaded, post-DSP stereo peak. Both a naturally quiet tail
// and the ceiling take the same continuous release to exact digital zero.
// Should a later reflection rise above the threshold during an early release,
// return smoothly to the natural gain; the ceiling may not be extended by it.
static inline float SGReverbTailProcess(SGReverbTailMeter *meter, float *left, float *right,
                                        uint32_t count, double rate, double elapsed, double limit) {
    if (!count || !(rate > 0) || !isfinite(rate)) return INFINITY;
    float peak = 0;
    for (uint32_t i = 0; i < count; i++) {
        float l=left[i], r=right[i];
        if (!isfinite(l) || !isfinite(r)) peak=INFINITY;
        else peak=fmaxf(peak,fmaxf(fabsf(l),fabsf(r)));
    }
    const double duration=count/rate;
    float deadlineGain=SGReverbTailTargetGain(elapsed+duration,limit);
    if (deadlineGain<1) meter->deadlineFading=true;
    if (peak>SGReverbTailQuietPeak && !meter->deadlineFading) {
        meter->releasing=false;
        meter->releaseSeconds=0;
        meter->quietSeconds=0;
        meter->zeroSeconds=0;
    }
    float earlyGain=1;
    if (meter->releasing) {
        meter->releaseSeconds+=duration;
        earlyGain=SGReverbTailCosine(SGReverbTailFadeSeconds-meter->releaseSeconds);
    }
    float from=meter->gain;
    float to=fminf(earlyGain,deadlineGain);
    if (meter->deadlineFading) to=fminf(from,to);
    // Previous buffer's endpoint is the next buffer's starting gain, even
    // when the AudioUnit callback pacing varies or a late reflection returns.
    if (from!=1 || to!=1) {
        for (uint32_t i=0;i<count;i++) {
            float gain=from+(to-from)*((float)(i+1)/count);
            left[i]=gain>0?left[i]*gain:0;
            right[i]=gain>0?right[i]*gain:0;
        }
    }
    meter->gain=to;
    // Count only buffers that were entirely emitted as digital zeros, not
    // quiet input or a final sample that happened to be zero.
    if (from==0 && to==0) meter->zeroSeconds+=duration;
    else meter->zeroSeconds=0;
    return peak;
}

static inline bool SGReverbTailObserve(SGReverbTailMeter *meter, float peak,
                                      uint32_t frames, double rate, double elapsed) {
    if (!(rate>0) || !isfinite(rate) || !isfinite(peak) || peak>SGReverbTailQuietPeak)
        meter->quietSeconds=0;
    else
        meter->quietSeconds+=frames/rate;
    if (!meter->deadlineFading && !meter->releasing &&
        elapsed>=SGReverbTailQuietSeconds && meter->quietSeconds>=SGReverbTailQuietSeconds) {
        meter->releasing=true;
        meter->releaseSeconds=0;
    }
    // Never ask hardware to stop simply because the input became quiet:
    // first render the release and actual silent output for the drain window.
    return (meter->releasing || meter->deadlineFading) &&
           meter->gain==0 && meter->zeroSeconds>=SGReverbTailDrainSeconds;
}
