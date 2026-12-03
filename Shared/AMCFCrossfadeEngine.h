#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, AMCFCrossfadeMode) {
    AMCFCrossfadeModeAuto = 0,
    AMCFCrossfadeModeManual = 1,
};

typedef NS_ENUM(NSInteger, AMCFCurveStyle) {
    AMCFCurveStyleEqualPower = 0,
    AMCFCurveStyleLogExp = 1,
    AMCFCurveStyleSCurve = 2,
    AMCFCurveStyleLinear = 3,
};

typedef NS_ENUM(NSInteger, AMCFAtmosPolicy) {
    AMCFAtmosPolicySkipMismatch = 0,
    AMCFAtmosPolicyOptimizeKeep = 1,
    AMCFAtmosPolicyForceStereo = 2,
};

typedef struct {
    float startVolume;
    float endVolume;
    double normalizedStart;
    double normalizedDuration;
} AMCFRampSegment;

@interface AMCFTrackInfo : NSObject
@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, copy, nullable) NSString *artist;
@property (nonatomic, copy, nullable) NSString *albumID;
@property (nonatomic, copy, nullable) NSString *albumTitle;
@property (nonatomic, assign) NSInteger discNumber;
@property (nonatomic, assign) NSInteger trackNumber;
@property (nonatomic, assign) double duration;
@property (nonatomic, assign) double firstLyricStart;
@property (nonatomic, assign) double lastLyricEnd;
@property (nonatomic, assign) BOOL isSpatialAudio;
@property (nonatomic, assign) BOOL spatialMetadataKnown;
@end

@interface AMCFSettingsState : NSObject
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) AMCFCrossfadeMode mode;
@property (nonatomic, assign) double manualSeconds;
@property (nonatomic, assign) double autoMaxSeconds;
@property (nonatomic, assign) double autoDefaultSeconds;
@property (nonatomic, assign) AMCFCurveStyle curveStyle;
@property (nonatomic, assign) AMCFAtmosPolicy atmosPolicy;
@property (nonatomic, assign) BOOL skipSameAlbumSequential;
@property (nonatomic, assign) BOOL debugLogging;
@end

@interface AMCFPlaybackContext : NSObject
@property (nonatomic, assign) BOOL isShuffle;
@property (nonatomic, assign) BOOL isRepeatOne;
@property (nonatomic, assign) BOOL isExternalPlayback;
@end

@interface AMCFTransitionPlan : NSObject
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) double duration;
@property (nonatomic, assign) AMCFCurveStyle curveStyle;
@property (nonatomic, assign) BOOL isAutoMode;
@property (nonatomic, copy) NSString *reason;
@end

#ifdef __cplusplus
extern "C" {
#endif

double AMCFClampDouble(double value, double minValue, double maxValue);

double AMCFVolumeForFadeIn(AMCFCurveStyle style, double progress);
double AMCFVolumeForFadeOut(AMCFCurveStyle style, double progress);

void AMCFGenerateRampSegments(AMCFCurveStyle style,
                              BOOL isFadeIn,
                              NSUInteger segmentCount,
                              AMCFRampSegment *outSegments);

BOOL AMCFShouldTreatAsSameAlbumSequential(AMCFTrackInfo * _Nullable outgoing,
                                          AMCFTrackInfo * _Nullable incoming);

AMCFTransitionPlan *AMCFComputeTransitionPlan(AMCFTrackInfo * _Nullable outgoing,
                                              AMCFTrackInfo * _Nullable incoming,
                                              AMCFPlaybackContext * _Nullable context,
                                              AMCFSettingsState *settings);

CMTime AMCFComputeAdvanceTimeForOverlappedPlayback(double outgoingDuration,
                                                   double crossfadeDuration);

BOOL AMCFExtractLyricBoundsFromTTML(NSString * _Nullable ttml,
                                    double * _Nullable outFirstLyricStart,
                                    double * _Nullable outLastLyricEnd);

NSString *AMCFDescribeTTMLTailForDiagnostics(NSString * _Nullable ttml);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
