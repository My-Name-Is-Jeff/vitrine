#import "SGDSPEffects.h"
#import <math.h>
#import <stdlib.h>

// Everything is made from noise as it plays, so there is no file to carry and nothing repeats.
enum { kDrops = 12, kHop = 64 };

typedef struct {
    float phase, step, level, decay, left, right;
} Drop;

typedef struct {
    float pink[3], brown, low, high, band;
} Lane;

struct SGDSPAmbient {
    int sound;
    double rate;
    float level, target, follow;  // the level reached, the one asked for and the gain on it
    uint32_t seed;
    double time;                  // seconds, for the swells and the gusts
    float brownKeep, lowMix, highMix;
    Lane lanes[2];
    Drop drops[kDrops];
};

// What brings each sound to about the same loudness, -18 LUFS at 100%.
static const float kLoudness[SGDSPAmbientSoundCount] = {0.376f, 0.490f, 0.716f, 0.107f, 0.263f, 0.490f};

// -1 ... 1.
static inline float noise(uint32_t *seed) {
    *seed ^= *seed << 13;
    *seed ^= *seed >> 17;
    *seed ^= *seed << 5;
    return (float)(int32_t)*seed / 2147483648.0f;
}

static float onePole(double rate, double frequency) {
    return (float)(1 - exp(-2 * M_PI * frequency / rate));
}

static float gainFor(double level) {
    double share = fmax(0, fmin(level, 100)) / 100;
    return (float)(share * share);
}

SGDSPAmbient *SGDSPAmbientCreate(double rate, int sound, double level) {
    SGDSPAmbient *ambient = calloc(1, sizeof *ambient);
    if (!ambient) return NULL;
    ambient->sound = sound < 0 ? 0 : sound >= SGDSPAmbientSoundCount ? SGDSPAmbientSoundCount - 1 : sound;
    ambient->rate = rate;
    ambient->seed = 0x9e3779b9;
    ambient->target = gainFor(level);   // from silence, over the first block
    ambient->follow = 1;
    ambient->brownKeep = 1 - onePole(rate, 20);
    ambient->lowMix = onePole(rate, 500);
    ambient->highMix = onePole(rate, 7000);
    return ambient;
}

void SGDSPAmbientSet(SGDSPAmbient *ambient, double level) {
    ambient->target = gainFor(level);
}

void SGDSPAmbientFollow(SGDSPAmbient *ambient, float gain) {
    ambient->follow = gain;
}

int SGDSPAmbientSound(const SGDSPAmbient *ambient) {
    return ambient->sound;
}

// Paul Kellet's three poles, -3 dB an octave.
static inline float pinkTick(Lane *lane, float white) {
    lane->pink[0] = 0.99765f * lane->pink[0] + white * 0.0990460f;
    lane->pink[1] = 0.96300f * lane->pink[1] + white * 0.2965164f;
    lane->pink[2] = 0.57000f * lane->pink[2] + white * 1.0526913f;
    return 0.2f * (lane->pink[0] + lane->pink[1] + lane->pink[2] + white * 0.1848f);
}

// A swell that rises faster than it falls, 0 ... 1, once in `period` seconds.
static float swell(double time, double period) {
    double at = time / period - floor(time / period);
    double shape = at < 0.35 ? at / 0.35 : (1 - at) / 0.65;
    return (float)(shape * shape * (3 - 2 * shape));
}

static void startDrop(SGDSPAmbient *ambient) {
    for (int i = 0; i < kDrops; i++) {
        Drop *drop = &ambient->drops[i];
        if (drop->level > 1e-4f) continue;
        float pitch = 0.5f + 0.5f * noise(&ambient->seed), size = 0.5f + 0.5f * noise(&ambient->seed), side = 0.5f + 0.5f * noise(&ambient->seed);
        drop->phase = 0;
        drop->step = (float)(2 * M_PI * (1400 + 4200 * pitch) / ambient->rate);
        drop->level = 0.04f + 0.3f * size * size * size;
        drop->decay = (float)exp(-1 / ((0.002 + 0.006 * (1 - pitch)) * ambient->rate));
        drop->left = sqrtf(1 - side);
        drop->right = sqrtf(side);
        return;
    }
}

void SGDSPAmbientRun(void *state, float *left, float *right, uint32_t frames) {
    SGDSPAmbient *ambient = state;
    float *lanes[2] = {left, right};
    float loudness = kLoudness[ambient->sound], to = ambient->target * ambient->follow, step = (to - ambient->level) / frames;
    if (to == 0 && ambient->level == 0) return;
    for (uint32_t done = 0; done < frames; done += kHop) {
        uint32_t count = frames - done < kHop ? frames - done : kHop;
        for (int c = 0; c < 2; c++) {
            Lane *lane = &ambient->lanes[c];
            float *out = lanes[c] + done, level = (ambient->level + step * done) * loudness;
            // The other ear hears the sea and the wind a moment later.
            double time = ambient->time + 0.35 * c;
            switch (ambient->sound) {
            case SGDSPAmbientRain:
                for (uint32_t i = 0; i < count; i++) {
                    float pink = pinkTick(lane, noise(&ambient->seed));
                    lane->low += ambient->lowMix * (pink - lane->low);
                    lane->high += ambient->highMix * (pink - lane->low - lane->high);
                    out[i] += (level + step * loudness * i) * lane->high;
                }
                break;
            case SGDSPAmbientWaves: {
                float near = swell(time, 9.7), far = 0.6f * swell(time + 4, 13.9), wave = near > far ? near : far;
                float body = 0.12f + 0.55f * wave, foam = 0.03f + 0.9f * wave * wave;
                for (uint32_t i = 0; i < count; i++) {
                    float pink = pinkTick(lane, noise(&ambient->seed));
                    lane->low += ambient->lowMix * (pink - lane->low);
                    out[i] += (level + step * loudness * i) * (body * lane->low + foam * (pink - lane->low));
                }
                break;
            }
            case SGDSPAmbientWind: {
                double gust = 0.55 * sin(0.41 * time) + 0.3 * sin(1.13 * time + 1) + 0.15 * sin(2.7 * time + 2);
                float tune = (float)(2 * sin(M_PI * 380 * pow(2, 0.9 * gust) / ambient->rate)), blow = (float)(0.35 + 0.3 * (gust + 1));
                for (uint32_t i = 0; i < count; i++) {
                    float pink = pinkTick(lane, noise(&ambient->seed));
                    lane->low += tune * lane->band;
                    lane->band += tune * (pink - lane->low - 0.6f * lane->band);
                    out[i] += (level + step * loudness * i) * blow * (lane->band + 0.4f * lane->low);
                }
                break;
            }
            case SGDSPAmbientWhite:
                for (uint32_t i = 0; i < count; i++) out[i] += (level + step * loudness * i) * noise(&ambient->seed);
                break;
            case SGDSPAmbientPink:
                for (uint32_t i = 0; i < count; i++) out[i] += (level + step * loudness * i) * pinkTick(lane, noise(&ambient->seed));
                break;
            case SGDSPAmbientBrown:
                for (uint32_t i = 0; i < count; i++) {
                    lane->brown = ambient->brownKeep * lane->brown + 0.05f * noise(&ambient->seed);
                    out[i] += (level + step * loudness * i) * lane->brown;
                }
                break;
            }
        }
        if (ambient->sound == SGDSPAmbientRain) {
            // About 90 drops a second.
            if (0.5f + 0.5f * noise(&ambient->seed) < 90 * count / ambient->rate) startDrop(ambient);
            float level = (ambient->level + step * done) * loudness;
            for (int d = 0; d < kDrops; d++) {
                Drop *drop = &ambient->drops[d];
                for (uint32_t i = 0; i < count && drop->level > 1e-4f; i++) {
                    float sound = level * drop->level * sinf(drop->phase);
                    left[done + i] += sound * drop->left;
                    right[done + i] += sound * drop->right;
                    drop->phase += drop->step;
                    drop->level *= drop->decay;
                }
            }
        }
        ambient->time += count / ambient->rate;
    }
    ambient->level = to;
}
