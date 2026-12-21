#import "TransitionEQ.h"
#import <MediaToolbox/MediaToolbox.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

typedef struct { double x1, x2, y1, y2; } MFDelayState;
typedef struct { double b0, b1, b2, a1, a2; } Coefficients;
typedef struct {
    double start, end, hz, depth, rate, lastEnd;
    int band, beats;
    bool incoming;
    MFDelayState delay[8];
} Filter;

static inline double unit(double x) { return fmin(1, fmax(0, x)); }

// Audio EQ Cookbook biquads. Shelves use slope 1. The bell has Q = 0.85.
static Coefficients coefficients(const Filter *f, double seconds) {
    double t = unit((seconds - f->start) / (f->end - f->start));
    double transfer = f->beats ? unit((t - 0.5) * f->beats * 0.5 + 0.5) : t*t*(3 - 2*t);
    double gain = -f->depth * (f->incoming ? 1 - transfer : transfer);
    double w = 2 * M_PI * fmin(f->hz / f->rate, 0.45);
    double A = pow(10, gain/40), c = cos(w), s = sin(w);
    if (f->band == 0) {
        double alpha = s / 1.7, a0 = 1 + alpha/A;
        return (Coefficients){(1 + alpha*A)/a0, -2*c/a0, (1 - alpha*A)/a0, -2*c/a0, (1 - alpha/A)/a0};
    }
    double k = f->band, p = A+1, m = A-1, beta = sqrt(2*A)*s;
    double a0 = p - k*m*c + beta;
    return (Coefficients){
        A*(p + k*m*c + beta)/a0, -2*A*(k*m + p*c)/a0, A*(p + k*m*c - beta)/a0,
        2*(k*m - p*c)/a0, (p - k*m*c - beta)/a0
    };
}

static void initialize(MTAudioProcessingTapRef tap, void *info, void **storage) { *storage = info; }
static void finalize(MTAudioProcessingTapRef tap) { free(MTAudioProcessingTapGetStorage(tap)); }
static void prepare(MTAudioProcessingTapRef tap, CMItemCount maxFrames, const AudioStreamBasicDescription *asbd) {
    Filter *f = MTAudioProcessingTapGetStorage(tap);
    f->rate = asbd->mFormatID == kAudioFormatLinearPCM &&
        (asbd->mFormatFlags & kAudioFormatFlagIsFloat) &&
        asbd->mBitsPerChannel == 32 && asbd->mChannelsPerFrame <= 8 ? asbd->mSampleRate : 0;
    f->lastEnd = -1;
    memset(f->delay, 0, sizeof(f->delay));
}

static void process(MTAudioProcessingTapRef tap, CMItemCount frames, MTAudioProcessingTapFlags flags,
                    AudioBufferList *list, CMItemCount *count, MTAudioProcessingTapFlags *outFlags) {
    CMTimeRange time = kCMTimeRangeInvalid;
    if (MTAudioProcessingTapGetSourceAudio(tap, frames, list, outFlags, &time, count) != noErr) {
        *count = 0;
        return;
    }
    Filter *f = MTAudioProcessingTapGetStorage(tap);
    if (!f->rate || *count <= 0 || !CMTIME_IS_NUMERIC(time.start)) return;
    double start = CMTimeGetSeconds(time.start), end = start + *count / f->rate;
    if (end <= f->start || start >= f->end) return;
    if (fabs(start - f->lastEnd) > 0.002 || (flags & kMTAudioProcessingTapFlag_StartOfStream))
        memset(f->delay, 0, sizeof(f->delay));
    f->lastEnd = end;
    CMItemCount first = (CMItemCount)fmax(0, ceil((f->start-start)*f->rate));
    CMItemCount last = (CMItemCount)fmin(*count, ceil((f->end-start)*f->rate));
    // Update coefficients per 32 samples. No locks, allocations or UI callbacks.
    for (CMItemCount base = first; base < last; base += 32) {
        Coefficients b = coefficients(f, start + base / f->rate);
        CMItemCount limit = MIN(last, base + 32);
        unsigned channel = 0;
        for (unsigned j = 0; j < list->mNumberBuffers; ++j) {
            AudioBuffer buffer = list->mBuffers[j];
            unsigned stride = buffer.mNumberChannels;
            if (!buffer.mData || !stride || channel+stride>8 ||
                buffer.mDataByteSize < *count * stride * sizeof(float)) return;
            float *data = buffer.mData;
            for (unsigned c = 0; c < stride; c++, channel++) {
                MFDelayState d = f->delay[channel];
                for (CMItemCount i = base; i < limit; i++) {
                    double x = data[i*stride+c];
                    double y = b.b0*x + b.b1*d.x1 + b.b2*d.x2 - b.a1*d.y1 - b.a2*d.y2;
                    d.x2 = d.x1; d.x1 = x; d.y2 = d.y1; d.y1 = y;
                    data[i*stride+c] = (float)y;
                }
                f->delay[channel] = d;
            }
        }
    }
}

AVAudioMix *MFTransitionMix(AVAssetTrack *track, double start, double end,
                          double hz, double depthDB, int band, int beats, BOOL incoming) {
    if (!track || !(start >= 0 && end > start && hz > 0 && depthDB > 0)) return nil;
    Filter *state = calloc(1, sizeof(Filter));
    if (!state) return nil;
    *state = (Filter){.start=start, .end=end, .hz=hz, .depth=depthDB,
                      .band=band, .beats=beats, .incoming=incoming};
    MTAudioProcessingTapCallbacks callbacks = {
        .version=kMTAudioProcessingTapCallbacksVersion_0, .clientInfo=state,
        .init=initialize, .finalize=finalize, .prepare=prepare, .process=process
    };
    MTAudioProcessingTapRef tap = NULL;
    if (MTAudioProcessingTapCreate(kCFAllocatorDefault,&callbacks,kMTAudioProcessingTapCreationFlag_PreEffects,&tap) != noErr) {
        free(state);
        return nil;
    }
    AVMutableAudioMixInputParameters *params = [AVMutableAudioMixInputParameters audioMixInputParametersWithTrack:track];
    params.audioTapProcessor = tap;
    CFRelease(tap);
    AVMutableAudioMix *mix = [AVMutableAudioMix audioMix];
    mix.inputParameters = @[params];
    return mix;
}
