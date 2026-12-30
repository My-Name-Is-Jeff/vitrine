// Real Apple Reverb2, using synthetic test signals only. The previous
// adaptive quiet stop could still leave nonzero samples; require a release
// and actual zero-output drain before asking the hardware to stop.
#import <Foundation/Foundation.h>
#import <assert.h>
#import "SGDSPEffects.h"
#import "SGReverbTail.h"

static double dB(float v) { return 20*log10(fmax(1e-12,v)); }
static float noise(uint32_t *seed) {
    *seed=*seed*1664525u+1013904223u;
    return (float)((double)*seed/2147483648.0-1);
}
static float emittedPeak(const float *l,const float *r,uint32_t count) {
    float peak=0; for(uint32_t i=0;i<count;i++)peak=fmaxf(peak,fmaxf(fabsf(l[i]),fabsf(r[i])));
    return peak;
}

static void checkTail(int preset, int amount, double rate, int shape, float postGain) {
    SGDSPReverb *room=SGDSPReverbCreate(rate,preset,amount);
    assert(room);
    float l[kSGDSPEffectMaxFrames],r[kSGDSPEffectMaxFrames],slow=0;
    uint32_t seed=0x4519ab07;
    unsigned excite=(unsigned)(5*rate/kSGDSPEffectMaxFrames);
    for (unsigned j=0;j<excite;j++) {
        for (unsigned i=0;i<kSGDSPEffectMaxFrames;i++) {
            double t=(j*kSGDSPEffectMaxFrames+i)/rate;
            float s=0;
            switch(shape) {
                case 0:s=.6f*sinf(2*M_PI*73*t);break; // sustained low tone
                case 1:s=(j==excite-1 && i==kSGDSPEffectMaxFrames-1)?1:0;break; // impulse immediately before Pause
                case 2:slow=.995f*slow+.005f*noise(&seed);s=.2f*sin(2*M_PI*110*t)+.5f*slow+.3f*noise(&seed);break;
                case 3:s=.001f*sinf(2*M_PI*73*t);break; // quiet excitation
            }
            l[i]=s;r[i]=shape==2?s*.5f:s;
        }
        SGDSPReverbRun(room,l,r,kSGDSPEffectMaxFrames);
    }
    const double limit=SGDSPReverbTailSeconds(preset);
    assert(limit>0 && limit<=SGReverbTailMaximumSeconds);
    SGReverbTailMeter meter;
    SGReverbTailResetMeter(&meter);
    double at=0,stopped=0;
    float oldPeak=0,finalPeak=0;
    bool deadline=false;
    // At 44.1 kHz a slice need not divide the deadline exactly. Leave the
    // same small bounded drain grace as the output queue.
    while(at<limit+SGReverbTailDeadlineGraceSeconds) {
        uint32_t count=kSGDSPEffectMaxFrames;
        memset(l,0,sizeof l);memset(r,0,sizeof r);
        SGDSPReverbRun(room,l,r,count);
        for(uint32_t i=0;i<count;i++){l[i]*=postGain;r[i]*=postGain;}
        float peak=SGReverbTailProcess(&meter,l,r,count,rate,at,limit);
        at+=count/rate;
        if(fabs(at-6.8)<.06)oldPeak=fmaxf(oldPeak,peak);
        if (!stopped && SGReverbTailObserve(&meter,peak,count,rate,at)) {
            stopped=at;finalPeak=peak;deadline=meter.deadlineFading;
            assert(meter.gain==0 && meter.zeroSeconds>=SGReverbTailDrainSeconds);
            assert(emittedPeak(l,r,count)==0); // previous policy failed this on quiet tails
        }
        // Keep rendering after readiness to expose any later peaks; a completed
        // natural release must not have missed an audible reflection.
        if (stopped && !deadline) assert(peak<=SGReverbTailQuietPeak);
    }
    assert(stopped>0 && stopped<=limit+SGReverbTailDeadlineGraceSeconds+1024/rate);
    assert(meter.gain==0);
    if(preset==8 && amount==100 && rate==48000 && shape==0 && postGain==1) {
        printf("Cathedral at legacy 6.8s: %.1f dBFS; drained at %.2fs (cap %.2fs)\n",dB(oldPeak),stopped,limit);
        assert(oldPeak>SGReverbTailQuietPeak && stopped>6.8);
    }
    printf("PASS preset=%d mix=%d rate=%.0f shape=%d postGain=%.0f drained=%.2fs limit=%.2fs pre=%.1fdBFS zero=%s\n",
           preset,amount,rate,shape,postGain,stopped,limit,dB(finalPeak),deadline?"deadline":"natural");
    SGDSPReverbFree(room);
}

static bool feed(SGReverbTailMeter *meter,float v,uint32_t count,double at,double limit) {
    float l[1024],r[1024];assert(count<=1024);
    for(uint32_t i=0;i<count;i++){l[i]=v;r[i]=-v;}
    float peak=SGReverbTailProcess(meter,l,r,count,48000,at,limit);
    bool ready=SGReverbTailObserve(meter,peak,count,48000,at+count/48000.0);
    if(ready)assert(emittedPeak(l,r,count)==0 && meter->gain==0 && meter->zeroSeconds>=SGReverbTailDrainSeconds);
    return ready;
}

static void checkMeter(void) {
    SGReverbTailMeter m;
    SGReverbTailResetMeter(&m);
    // Elapsed wall time cannot stand in for observed quiet frames.
    assert(!SGReverbTailObserve(&m,0,1,48000,8));
    assert(!m.releasing);
    SGReverbTailResetMeter(&m);
    // Opposite phase is still loud in both channels, even when mono is zero.
    assert(!feed(&m,.5f,480,0,10));assert(m.gain==1);
    // The old gate stopped after a brief below-threshold signal with gain 1.
    // The new gate must trigger only a release, not a hardware stop.
    double at=.01;
    for(int j=0;j<62;j++,at+=.01)assert(!feed(&m,SGReverbTailQuietPeak*.1f,480,at,10));
    assert(m.releasing && m.gain<1);
    for(int j=0;j<15;j++,at+=.01)assert(!feed(&m,SGReverbTailQuietPeak*.1f,480,at,10));
    float preReflection=m.gain;assert(preReflection<1 && preReflection>0);
    // An actual reflection arriving during the fade must cancel it and bring
    // the gain back continuously, not take the rest of the tail with it.
    assert(!feed(&m,SGReverbTailQuietPeak*10,480,at,10));at+=.01;
    assert(!m.releasing && m.gain==1 && m.zeroSeconds==0 && m.quietSeconds==0);
    assert(!SGReverbTailObserve(&m,INFINITY,1024,48000,at));
    bool ready=false;
    for(int j=0;j<170;j++,at+=.01)if(feed(&m,SGReverbTailQuietPeak*.1f,480,at,10)){ready=true;break;}
    assert(ready);
    assert(!feed(&m,SGReverbTailQuietPeak*10,480,at+.01,10)); // late reflection during drain/queue poll
    assert(!m.releasing && m.gain==1);
    // Persistent sound cannot keep a hardware tail alive forever. Irregular
    // callback slices exercise the deadline fade and exact zero drain.
    SGReverbTailResetMeter(&m);
    ready=false;at=4.2;
    uint32_t sizes[]={16,127,470,511,1024,512};int i=0;
    float prev=1;
    while(at<5+SGReverbTailDeadlineGraceSeconds && !ready) {
        uint32_t count=sizes[i++%6];
        ready=feed(&m,.5f,count,at,5);
        assert(m.gain<=prev && m.gain>=0);
        prev=m.gain;at+=count/48000.0;
    }
    assert(ready && m.deadlineFading && m.gain==0 && SGReverbTailTargetGain(4.851,5)==0);
    SGReverbTailResetMeter(&m);
    assert(m.gain==1 && m.quietSeconds==0 && m.zeroSeconds==0);
    puts("PASS meter: sample-time quiet, two channels, late reflection, nonfinite, exact zero release/drain, irregular slices, bounded deadline, reset");
}

int main(void) {
    @autoreleasepool {
        checkMeter();
        for(int p=0;p<SGDSPReverbPresetCount;p++)
            for(int amount=50;amount<=100;amount+=50)
                for(int rate=44100;rate<=48000;rate+=3900)
                    checkTail(p,amount,rate,0,1);
        const int rates[]={44100,48000,96000};
        for(int r=0;r<3;r++)for(int shape=0;shape<4;shape++)for(int gain=1;gain<=8;gain+=7)
            checkTail(8,100,rates[r],shape,gain);
        puts("PASS all reverb tail tests");
    }
}
