#import <AVFoundation/AVFoundation.h>

NS_ASSUME_NONNULL_BEGIN
// Band: -1 low shelf, 0 bell, 1 high shelf. Times are seconds in this track.
AVAudioMix * _Nullable MFTransitionMix(AVAssetTrack *track, double start, double end,
    double hz, double depthDB, int band, int beats, BOOL incoming);
NS_ASSUME_NONNULL_END
