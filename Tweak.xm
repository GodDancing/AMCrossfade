#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>

#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>

#import "Shared/AMCFConstants.h"
#import "Shared/AMCFCrossfadeEngine.h"

// MARK: - Private Runtime Declarations

@interface AVQueuePlayer (AMCFPrivate)
- (BOOL)supportsAdvanceTimeForOverlappedPlayback;
- (void)setSupportsAdvanceTimeForOverlappedPlayback:(BOOL)supports;
- (void)_setSupportsAdvanceTimeForOverlappedPlayback:(BOOL)supports;
- (void)mpc_setSupportsAdvanceTimeForOverlappedPlayback:(BOOL)supports;
- (BOOL)canOverlapPlaybackFromPlayerItem:(AVPlayerItem *)fromItem toPlayerItem:(AVPlayerItem *)toItem;
@end

@interface AVPlayer (AMCFAudioSession)
- (nullable id)audioSession;
- (void)setAudioSession:(nullable id)session;
@end

@interface AVPlayerItem (AMCFPrivate)
- (CMTime)advanceTimeForOverlappedPlayback;
- (void)setAdvanceTimeForOverlappedPlayback:(CMTime)advanceTime;
- (BOOL)advanceTimeForOverlappedPlaybackWasSet;
- (BOOL)isRenderingSpatialAudio;
- (BOOL)autoSwitchAtmosStreamVariants;
- (void)setAutoSwitchAtmosStreamVariants:(BOOL)flag;
@end

@protocol AMCFPlayerAudioFormatProtocol <NSObject>
@optional
- (BOOL)isSpatialized;
- (BOOL)isMultiChannel;
- (unsigned int)codec;
- (long long)sampleRate;
- (NSInteger)tier;
- (unsigned int)channelLayout;
@end

@protocol AMCFPlayerAudioFormatSelectionProtocol <NSObject>
@optional
- (nullable id<AMCFPlayerAudioFormatProtocol>)format;
@end

@protocol AMCFModelGenericAVItemAudioProtocol <NSObject>
@optional
- (nullable id<AMCFPlayerAudioFormatProtocol>)activeFormat;
- (nullable id<AMCFPlayerAudioFormatProtocol>)preferredFormat;
- (nullable id<AMCFPlayerAudioFormatSelectionProtocol>)preferredAudioAssetTypeSelection;
- (nullable NSArray *)availableSortedFormats;
- (nullable NSArray *)alternateFormats;
- (void)configureAVPlayerItemWithAudioFormat:(nullable id)format forceSpatial:(BOOL)forceSpatial;
@end

@interface AVMutableAudioMixInputParameters (AMCFPrivate)
- (void)setVolumeRampFromStartVolume:(float)startVolume
                         toEndVolume:(float)endVolume
                           timeRange:(CMTimeRange)timeRange
                            rampMode:(NSInteger)rampMode;
- (void)_setVolumeRampFromStartVolume:(float)startVolume
                          toEndVolume:(float)endVolume
                            timeRange:(CMTimeRange)timeRange
                             rampMode:(NSInteger)rampMode;
@end

@interface MPAVItem : NSObject
@property (nonatomic, readonly, nullable) AVPlayerItem *playerItem;
@property (nonatomic, readonly, copy, nullable) NSString *mainTitle;
@property (nonatomic, readonly, copy, nullable) NSString *artist;
@property (nonatomic, readonly, copy, nullable) NSString *album;
@property (nonatomic, readonly) long long albumStoreID;
@property (nonatomic, readonly) unsigned long long albumPersistentID;
@property (nonatomic, readonly, copy, nullable) NSString *cloudAlbumID;
@property (nonatomic, readonly) NSUInteger albumTrackNumber;
@property (nonatomic, readonly) NSUInteger discNumber;
@property (nonatomic, readonly) double durationIfAvailable;
@property (nonatomic, readonly) double durationInSeconds;
@property (nonatomic, readonly) BOOL durationIsValid;
@property (nonatomic, readonly) id modelGenericObject;
@end

@interface MPPlaybackUserDefaults : NSObject
- (MPShuffleType)musicShuffleType;
- (MPRepeatType)musicRepeatType;
@end

@protocol AMCFStoreLyricsResponseProtocol <NSObject>
@optional
- (nullable NSString *)lyricsContent;
- (nullable NSString *)TTML;
- (nullable id)lyrics;
@end

static NSString * _Nullable AMCFExtractTTMLFromLyricsResponse(id _Nullable response) {
    if (!response) {
        return nil;
    }
    if ([response isKindOfClass:[NSString class]]) {
        return (NSString *)response;
    }
    @try {
        if ([response respondsToSelector:@selector(TTML)]) {
            id val = [response TTML];
            if ([val isKindOfClass:[NSString class]] && [(NSString *)val length] > 0) {
                return (NSString *)val;
            }
        }
        if ([response respondsToSelector:@selector(lyricsContent)]) {
            id val = [response lyricsContent];
            if ([val isKindOfClass:[NSString class]] && [(NSString *)val length] > 0) {
                return (NSString *)val;
            }
        }
        if ([response respondsToSelector:@selector(lyrics)]) {
            id nested = [response lyrics];
            if ([nested isKindOfClass:[NSString class]] && [(NSString *)nested length] > 0) {
                return (NSString *)nested;
            }
            if (nested && [nested respondsToSelector:@selector(TTML)]) {
                id val = [nested TTML];
                if ([val isKindOfClass:[NSString class]] && [(NSString *)val length] > 0) {
                    return (NSString *)val;
                }
            }
            if (nested && [nested respondsToSelector:@selector(lyricsContent)]) {
                id val = [nested lyricsContent];
                if ([val isKindOfClass:[NSString class]] && [(NSString *)val length] > 0) {
                    return (NSString *)val;
                }
            }
        }
    } @catch (NSException *exception) {
    }
    return nil;
}

@protocol AMCFStoreLyricsRequestProtocol <NSObject>
@optional
- (void)setSong:(nullable id)song;
- (nullable NSOperation *)newOperationWithResponseHandler:(void (^)(id<AMCFStoreLyricsResponseProtocol> _Nullable response, NSError * _Nullable error))handler;
@end

@protocol AMCFStoreLyricsRequestOperationProtocol <NSObject>
@optional
- (void)setSongAdamID:(long long)adamID;
- (void)setResponseHandler:(void (^)(id<AMCFStoreLyricsResponseProtocol> _Nullable response, NSError * _Nullable error))handler;
@end

@protocol AMCFStoreIdentifierObjectProtocol <NSObject>
@optional
- (long long)storeItemInt64ID;
- (long long)storeSubscriptionAdamID;
- (nullable id)identifiers;
- (nullable id)universalStore;
- (long long)subscriptionAdamID;
- (long long)adamID;
- (long long)purchasedAdamID;
@end

static id _Nullable AMCFExtractModelSongFromMPAVItem(id mpItem) {
    if (!mpItem || ![mpItem respondsToSelector:@selector(modelGenericObject)]) {
        return nil;
    }
    @try {
        id genericObj = [mpItem modelGenericObject];
        if (!genericObj) {
            return nil;
        }
        Class songCls = NSClassFromString(@"MPModelSong");
        if ([genericObj respondsToSelector:@selector(song)]) {
            id song = ((id (*)(id, SEL))objc_msgSend)(genericObj, @selector(song));
            if (song && (!songCls || [song isKindOfClass:songCls])) {
                return song;
            }
        }
        if ([genericObj respondsToSelector:@selector(anyObject)]) {
            id anyObj = ((id (*)(id, SEL))objc_msgSend)(genericObj, @selector(anyObject));
            if (anyObj) {
                if (!songCls || [anyObj isKindOfClass:songCls]) {
                    return anyObj;
                }
                if ([anyObj respondsToSelector:@selector(song)]) {
                    id nested = ((id (*)(id, SEL))objc_msgSend)(anyObj, @selector(song));
                    if (nested && [nested isKindOfClass:songCls]) {
                        return nested;
                    }
                }
            }
        }
    } @catch (NSException *exception) {
    }
    return nil;
}

static long long AMCFExtractAdamIDFromMPAVItem(id mpItem) {
    if (!mpItem) {
        return 0;
    }
    @try {
        if ([mpItem respondsToSelector:@selector(storeItemInt64ID)]) {
            long long v = ((long long (*)(id, SEL))objc_msgSend)(mpItem, @selector(storeItemInt64ID));
            if (v > 0) {
                return v;
            }
        }
        if ([mpItem respondsToSelector:@selector(storeSubscriptionAdamID)]) {
            long long v = ((long long (*)(id, SEL))objc_msgSend)(mpItem, @selector(storeSubscriptionAdamID));
            if (v > 0) {
                return v;
            }
        }
        id song = AMCFExtractModelSongFromMPAVItem(mpItem);
        if (song && [song respondsToSelector:@selector(identifiers)]) {
            id ident = ((id (*)(id, SEL))objc_msgSend)(song, @selector(identifiers));
            if (ident && [ident respondsToSelector:@selector(universalStore)]) {
                id uni = ((id (*)(id, SEL))objc_msgSend)(ident, @selector(universalStore));
                if (uni) {
                    if ([uni respondsToSelector:@selector(subscriptionAdamID)]) {
                        long long v = ((long long (*)(id, SEL))objc_msgSend)(uni, @selector(subscriptionAdamID));
                        if (v > 0) {
                            return v;
                        }
                    }
                    if ([uni respondsToSelector:@selector(adamID)]) {
                        long long v = ((long long (*)(id, SEL))objc_msgSend)(uni, @selector(adamID));
                        if (v > 0) {
                            return v;
                        }
                    }
                    if ([uni respondsToSelector:@selector(purchasedAdamID)]) {
                        long long v = ((long long (*)(id, SEL))objc_msgSend)(uni, @selector(purchasedAdamID));
                        if (v > 0) {
                            return v;
                        }
                    }
                }
            }
        }
    } @catch (NSException *exception) {
    }
    return 0;
}

// MARK: - State Models

@interface AMCFItemState : NSObject
@property (nonatomic, assign) double introFadeDuration;
@property (nonatomic, assign) BOOL introFadeCleared;
@property (nonatomic, assign) double outroFadeDuration;
@property (nonatomic, assign) double maxReachedTime;
@property (nonatomic, assign) BOOL tweakManagedAudioMix;
@property (nonatomic, assign) BOOL tweakManagedForwardEndTime;
@property (nonatomic, assign) BOOL hasScheduledAdvance;
@property (nonatomic, assign) double scheduledAdvanceSeconds;
@property (nonatomic, assign) BOOL tailPrewarmAttempted;
@property (nonatomic, assign) BOOL tailPrewarmInFlight;
@property (nonatomic, assign) BOOL tailPrewarmReady;
@property (nonatomic, assign) BOOL tailPrestarted;
@property (nonatomic, assign) BOOL tailPrewarmFailed;
@property (nonatomic, strong, nullable) AMCFTrackInfo *cachedTrackInfo;
@property (nonatomic, assign) double cachedTrackDuration;
@property (nonatomic, assign) BOOL trackInfoDirty;
@property (nonatomic, assign) BOOL tweakOverrodeSpatialization;
@property (nonatomic, assign) AVAudioSpatializationFormats savedSpatializationFormats;
@property (nonatomic, assign) BOOL tweakConfiguredStereoFormat;
@property (nonatomic, assign) BOOL tweakDisabledAtmosVariantSwitch;
@property (nonatomic, assign) BOOL tweakBoostedForwardBuffer;
@property (nonatomic, assign) double savedForwardBufferDuration;
@property (nonatomic, copy, nullable) NSString *appliedSignature;
@end

@implementation AMCFItemState
@end

@interface AMCFPlayerState : NSObject
@property (nonatomic, assign) BOOL isMusicAudioPlayer;
@property (nonatomic, assign) BOOL isOverlapping;
@property (nonatomic, assign) BOOL expectingEarlyAdvance;
@property (nonatomic, assign) CFTimeInterval earlyAdvanceArmedAt;
@property (nonatomic, assign) double armedSwitchSeconds;
@property (nonatomic, assign) NSInteger manualAdvanceDepth;
@property (nonatomic, weak, nullable) AVPlayerItem *activeOutgoingItem;
@property (nonatomic, weak, nullable) AVPlayerItem *activeIncomingItem;
@property (nonatomic, weak, nullable) AVPlayerItem *lastCurrentItem;
@end

@implementation AMCFPlayerState
@end

@interface AMCFLyricBoundsEntry : NSObject
@property (nonatomic, assign) double firstLyricStart;
@property (nonatomic, assign) double lastLyricEnd;
@end

@implementation AMCFLyricBoundsEntry
@end

// MARK: - Coordinator

static const void *kAMCFItemStateKey = &kAMCFItemStateKey;
static const void *kAMCFPlayerStateKey = &kAMCFPlayerStateKey;

static NSString *AMCFOverlappedWillBeginName = @"AVPlayerItemOverlappedPlaybackWillBeginNotification";
static NSString *AMCFOverlappedDidCompleteName = @"AVPlayerItemOverlappedPlaybackDidCompleteNotification";

static BOOL AMCFIsItemStreaming(AVPlayerItem *item) {
    AVAsset *asset = item.asset;
    if (asset && [asset respondsToSelector:@selector(_isStreaming)]) {
        return ((BOOL (*)(id, SEL))objc_msgSend)(asset, @selector(_isStreaming));
    }
    return NO;
}

static inline FourCharCode AMCFFourCC(uint8_t a, uint8_t b, uint8_t c, uint8_t d) {
    return ((FourCharCode)a << 24) | ((FourCharCode)b << 16) | ((FourCharCode)c << 8) | (FourCharCode)d;
}

static BOOL AMCFIsDolbyOrMultichannelCodec(FourCharCode code) {
    return (code == AMCFFourCC('e', 'c', '-', '3') ||
            code == AMCFFourCC('a', 'c', '-', '3') ||
            code == AMCFFourCC('a', 'c', '-', '4') ||
            code == AMCFFourCC('q', 'a', 'c', '3') ||
            code == AMCFFourCC('m', 'l', 'p', 'a'));
}

static BOOL AMCFIsAudioFormatSpatial(id _Nullable fmt) {
    if (!fmt) {
        return NO;
    }
    @try {
        if ([fmt respondsToSelector:@selector(isSpatialized)] &&
            ((BOOL (*)(id, SEL))objc_msgSend)(fmt, @selector(isSpatialized))) {
            return YES;
        }
        if ([fmt respondsToSelector:@selector(isMultiChannel)] &&
            ((BOOL (*)(id, SEL))objc_msgSend)(fmt, @selector(isMultiChannel))) {
            return YES;
        }
        if ([fmt respondsToSelector:@selector(codec)]) {
            unsigned int codec = ((unsigned int (*)(id, SEL))objc_msgSend)(fmt, @selector(codec));
            if (AMCFIsDolbyOrMultichannelCodec((FourCharCode)codec)) {
                return YES;
            }
        }
    } @catch (NSException *exception) {
    }
    return NO;
}

static id _Nullable AMCFBestStereoFormatFromMPItem(id _Nullable mpItem) {
    if (!mpItem) {
        return nil;
    }
    @try {
        NSMutableArray *candidates = [NSMutableArray array];
        if ([mpItem respondsToSelector:@selector(availableSortedFormats)]) {
            NSArray *sorted = ((id (*)(id, SEL))objc_msgSend)(mpItem, @selector(availableSortedFormats));
            if ([sorted isKindOfClass:[NSArray class]]) {
                [candidates addObjectsFromArray:sorted];
            }
        }
        if ([mpItem respondsToSelector:@selector(alternateFormats)]) {
            NSArray *alts = ((id (*)(id, SEL))objc_msgSend)(mpItem, @selector(alternateFormats));
            if ([alts isKindOfClass:[NSArray class]]) {
                [candidates addObjectsFromArray:alts];
            }
        }
        for (id fmt in candidates) {
            if (!AMCFIsAudioFormatSpatial(fmt)) {
                return fmt;
            }
        }
    } @catch (NSException *exception) {
    }
    return nil;
}

static BOOL AMCFDetectSpatialAudioForItem(AVPlayerItem * _Nullable item, id _Nullable mpItem, BOOL * _Nullable outKnown) {
    if (!item) {
        if (outKnown) {
            *outKnown = NO;
        }
        return NO;
    }

    if ([item respondsToSelector:@selector(allowedAudioSpatializationFormats)] &&
        item.allowedAudioSpatializationFormats == AVAudioSpatializationFormatNone) {
        if (outKnown) {
            *outKnown = YES;
        }
        return NO;
    }

    @try {
        if ([item respondsToSelector:@selector(isRenderingSpatialAudio)] && [item isRenderingSpatialAudio]) {
            if (outKnown) {
                *outKnown = YES;
            }
            return YES;
        }
    } @catch (NSException *exception) {
    }

    AVAsset *asset = item.asset;
    if (asset && [asset statusOfValueForKey:@"tracks" error:NULL] == AVKeyValueStatusLoaded) {
        for (AVAssetTrack *track in asset.tracks) {
            if ([track.mediaType isEqualToString:AVMediaTypeAudio]) {
                id descObj = track.formatDescriptions.firstObject;
                if (descObj) {
                    CMFormatDescriptionRef desc = (__bridge CMFormatDescriptionRef)descObj;
                    FourCharCode subType = CMFormatDescriptionGetMediaSubType(desc);
                    const AudioStreamBasicDescription *asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc);
                    BOOL trackIsSpatial = AMCFIsDolbyOrMultichannelCodec(subType) || (asbd != NULL && asbd->mChannelsPerFrame > 2);
                    if (trackIsSpatial) {
                        if (outKnown) {
                            *outKnown = YES;
                        }
                        return YES;
                    }
                    if (!AMCFIsItemStreaming(item)) {
                        if (outKnown) {
                            *outKnown = YES;
                        }
                        return NO;
                    }
                }
            }
        }
    }

    if (mpItem) {
        @try {
            if ([mpItem respondsToSelector:@selector(activeFormat)]) {
                id activeFmt = ((id (*)(id, SEL))objc_msgSend)(mpItem, @selector(activeFormat));
                if (activeFmt) {
                    if (outKnown) {
                        *outKnown = YES;
                    }
                    return AMCFIsAudioFormatSpatial(activeFmt);
                }
            }
            if ([mpItem respondsToSelector:@selector(preferredFormat)]) {
                id prefFmt = ((id (*)(id, SEL))objc_msgSend)(mpItem, @selector(preferredFormat));
                if (prefFmt) {
                    if (outKnown) {
                        *outKnown = YES;
                    }
                    return AMCFIsAudioFormatSpatial(prefFmt);
                }
            }
            if ([mpItem respondsToSelector:@selector(preferredAudioAssetTypeSelection)]) {
                id selObj = ((id (*)(id, SEL))objc_msgSend)(mpItem, @selector(preferredAudioAssetTypeSelection));
                if (selObj && [selObj respondsToSelector:@selector(format)]) {
                    id selFmt = ((id (*)(id, SEL))objc_msgSend)(selObj, @selector(format));
                    if (selFmt) {
                        if (outKnown) {
                            *outKnown = YES;
                        }
                        return AMCFIsAudioFormatSpatial(selFmt);
                    }
                }
            }
        } @catch (NSException *exception) {
        }
    }

    if (item.status == AVPlayerItemStatusReadyToPlay) {
        if (outKnown) {
            *outKnown = YES;
        }
        return NO;
    }

    if (outKnown) {
        *outKnown = NO;
    }
    return NO;
}

static NSString *AMCFSpatialTagForTrack(BOOL known, BOOL isSpatial) {
    if (!known) {
        return @"?";
    }
    return isSpatial ? @"YES" : @"NO";
}

static double AMCFLoadedBufferDuration(AVPlayerItem *item) {
    if (!item) {
        return 0.0;
    }
    double maxEnd = 0.0;
    for (NSValue *val in item.loadedTimeRanges) {
        CMTimeRange range = [val CMTimeRangeValue];
        if (CMTIME_IS_NUMERIC(range.start) && CMTIME_IS_NUMERIC(range.duration)) {
            double end = CMTimeGetSeconds(CMTimeRangeGetEnd(range));
            if (isfinite(end) && end > maxEnd) {
                maxEnd = end;
            }
        }
    }
    return maxEnd;
}

static NSString *AMCFAudioFormatTag(AVPlayerItem *item) {
    AVAsset *asset = item.asset;
    if (!asset) {
        return @"none";
    }
    if ([asset statusOfValueForKey:@"tracks" error:NULL] != AVKeyValueStatusLoaded) {
        return @"unloaded";
    }
    for (AVAssetTrack *track in asset.tracks) {
        if ([track.mediaType isEqualToString:AVMediaTypeAudio]) {
            id desc = track.formatDescriptions.firstObject;
            if (desc) {
                FourCharCode code = CMFormatDescriptionGetMediaSubType((__bridge CMFormatDescriptionRef)desc);
                char chars[5];
                chars[0] = (char)((code >> 24) & 0xFF);
                chars[1] = (char)((code >> 16) & 0xFF);
                chars[2] = (char)((code >> 8) & 0xFF);
                chars[3] = (char)(code & 0xFF);
                chars[4] = '\0';
                for (int i = 0; i < 4; i++) {
                    if (chars[i] < 0x20 || chars[i] > 0x7E) {
                        chars[i] = '.';
                    }
                }
                return [NSString stringWithUTF8String:chars] ?: @"unkn";
            }
        }
    }
    return @"none";
}

static void AMCFResolveNotificationNames(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CFStringRef *willBegin = (CFStringRef *)dlsym(RTLD_DEFAULT, "AVPlayerItemOverlappedPlaybackWillBeginNotification");
        if (willBegin && *willBegin) {
            AMCFOverlappedWillBeginName = (__bridge NSString *)(*willBegin);
        }
        CFStringRef *didComplete = (CFStringRef *)dlsym(RTLD_DEFAULT, "AVPlayerItemOverlappedPlaybackDidCompleteNotification");
        if (didComplete && *didComplete) {
            AMCFOverlappedDidCompleteName = (__bridge NSString *)(*didComplete);
        }
    });
}

static AMCFItemState *AMCFGetItemState(AVPlayerItem *item) {
    if (!item) {
        return nil;
    }
    AMCFItemState *state = objc_getAssociatedObject(item, kAMCFItemStateKey);
    if (!state) {
        state = [[AMCFItemState alloc] init];
        objc_setAssociatedObject(item, kAMCFItemStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static AMCFPlayerState *AMCFGetPlayerState(AVQueuePlayer *player) {
    if (!player) {
        return nil;
    }
    AMCFPlayerState *state = objc_getAssociatedObject(player, kAMCFPlayerStateKey);
    if (!state) {
        state = [[AMCFPlayerState alloc] init];
        objc_setAssociatedObject(player, kAMCFPlayerStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

@interface AMCFCoordinator : NSObject
+ (instancetype)shared;
- (void)reloadSettings;
- (void)registerQueuePlayer:(AVQueuePlayer *)player;
- (void)linkMPAVItem:(id)mpItem toPlayerItem:(nullable AVPlayerItem *)playerItem;
- (void)recordTTML:(nullable NSString *)ttml;
- (void)scheduleEvaluateForReason:(NSString *)reason;
- (void)handleManualAdvanceOnPlayer:(AVQueuePlayer *)player;
- (void)clearLogsAndSnapshot;
- (void)writeStatusSnapshotNow;
@end

@implementation AMCFCoordinator {
    AMCFSettingsState *_settings;
    NSHashTable<AVQueuePlayer *> *_players;
    NSMapTable<AVPlayerItem *, id> *_playerItemToMPItem;
    NSMutableDictionary<NSString *, AMCFLyricBoundsEntry *> *_lyricCache;
    NSMutableArray<NSString *> *_lyricCacheOrder;
    NSMutableSet<NSString *> *_lyricsPrefetchAttempted;
    NSOperationQueue *_lyricsPrefetchQueue;
    NSLock *_cacheLock;
    NSMutableArray<NSString *> *_logRing;
    NSDateFormatter *_logDateFormatter;
    NSTimer *_heartbeatTimer;
    BOOL _evaluatePending;
    BOOL _snapshotFlushPending;
    CFTimeInterval _lastHeartbeatWallTime;

    NSString *_lastOutgoingTitle;
    NSString *_lastIncomingTitle;
    AMCFTransitionPlan *_lastPlan;
    NSString *_lastDecisionSummary;
    NSString *_lastLoggedPairKey;
    double _lastOutgoingDuration;
    double _lastIncomingDuration;
    double _lastOutgoingLyricEnd;
    double _lastIncomingLyricStart;
    double _lastScheduledAdvanceSeconds;
    NSString *_lastMechanismSummary;
    BOOL _lastOutgoingSpatial;
    BOOL _lastOutgoingSpatialKnown;
    BOOL _lastIncomingSpatial;
    BOOL _lastIncomingSpatialKnown;
    BOOL _tweakLockedSampleRate;

    dispatch_queue_t _tailQueue;
    AVPlayer *_tailPlayer;
    AVPlayerItem *_tailItem;
    NSTimer *_tailFadeTimer;
    CFTimeInterval _tailStartTime;
    double _tailFadeDuration;
    double _tailSeekStartSeconds;
    AMCFCurveStyle _tailCurveStyle;
    BOOL _tailPlaybackActive;
    BOOL _tailPrestartStarted;
    BOOL _tailFadeArmed;
    BOOL _tailDRMBlocked;
}

+ (instancetype)shared {
    static AMCFCoordinator *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[AMCFCoordinator alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        AMCFResolveNotificationNames();
        _settings = AMCFLoadSettingsState();
        _players = [NSHashTable weakObjectsHashTable];
        _playerItemToMPItem = [NSMapTable weakToWeakObjectsMapTable];
        _lyricCache = [NSMutableDictionary dictionary];
        _lyricCacheOrder = [NSMutableArray array];
        _lyricsPrefetchAttempted = [NSMutableSet set];
        _lyricsPrefetchQueue = [[NSOperationQueue alloc] init];
        _lyricsPrefetchQueue.maxConcurrentOperationCount = 2;
        _lyricsPrefetchQueue.qualityOfService = NSQualityOfServiceUtility;
        _cacheLock = [[NSLock alloc] init];
        _logRing = [NSMutableArray array];
        _logDateFormatter = [[NSDateFormatter alloc] init];
        _logDateFormatter.dateFormat = @"HH:mm:ss.SSS";
        _logDateFormatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
        _tailQueue = dispatch_queue_create("com.goddancing.amcrossfade.tail", attr);

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self
               selector:@selector(handleOverlappedWillBegin:)
                   name:AMCFOverlappedWillBeginName
                 object:nil];
        [nc addObserver:self
               selector:@selector(handleOverlappedDidComplete:)
                   name:AMCFOverlappedDidCompleteName
                 object:nil];
        [nc addObserver:self
               selector:@selector(handleTimeJumped:)
                   name:AVPlayerItemTimeJumpedNotification
                 object:nil];
        [nc addObserver:self
               selector:@selector(handleItemDidPlayToEnd:)
                   name:AVPlayerItemDidPlayToEndTimeNotification
                 object:nil];

        [self appendLog:[NSString stringWithFormat:@"init enabled=%d mode=%ld manual=%.1fs autoMax=%.1fs autoDefault=%.1fs curve=%ld atmos=%ld",
                         _settings.enabled,
                         (long)_settings.mode,
                         _settings.manualSeconds,
                         _settings.autoMaxSeconds,
                         _settings.autoDefaultSeconds,
                         (long)_settings.curveStyle,
                         (long)_settings.atmosPolicy]
                  force:YES];
    }
    return self;
}

- (void)appendLog:(NSString *)message force:(BOOL)force {
    if (message.length == 0) {
        return;
    }
    if (!force && !_settings.debugLogging) {
        return;
    }
    [_cacheLock lock];
    NSString *line = [NSString stringWithFormat:@"[%@] %@", [_logDateFormatter stringFromDate:[NSDate date]], message];
    [_logRing addObject:line];
    while (_logRing.count > 120) {
        [_logRing removeObjectAtIndex:0];
    }
    [_cacheLock unlock];
    if (_settings.debugLogging) {
        NSLog(@"[AMCrossfade] %@", message);
    }
}

- (void)clearLogsAndSnapshot {
    [_cacheLock lock];
    [_logRing removeAllObjects];
    [_cacheLock unlock];
    _lastLoggedPairKey = nil;
    [self appendLog:@"=== logs cleared ===" force:YES];
    [self writeStatusSnapshotNow];
}

- (void)scheduleStatusSnapshotFlushAfter:(NSTimeInterval)delay {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self scheduleStatusSnapshotFlushAfter:delay];
        });
        return;
    }
    if (_snapshotFlushPending) {
        return;
    }
    _snapshotFlushPending = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(0.05, delay) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        strongSelf->_snapshotFlushPending = NO;
        [strongSelf writeStatusSnapshotNow];
    });
}

- (void)reloadSettings {
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_settings = AMCFLoadSettingsState();
        [self appendLog:[NSString stringWithFormat:@"prefs reloaded enabled=%d mode=%ld manual=%.1fs autoMax=%.1fs autoDefault=%.1fs curve=%ld atmos=%ld skipAlbum=%d",
                         self->_settings.enabled,
                         (long)self->_settings.mode,
                         self->_settings.manualSeconds,
                         self->_settings.autoMaxSeconds,
                         self->_settings.autoDefaultSeconds,
                         (long)self->_settings.curveStyle,
                         (long)self->_settings.atmosPolicy,
                         self->_settings.skipSameAlbumSequential]
                  force:YES];
        self->_lastLoggedPairKey = nil;
        for (AVQueuePlayer *player in [self->_players allObjects]) {
            for (AVPlayerItem *it in player.items) {
                AMCFGetItemState(it).trackInfoDirty = YES;
            }
        }
        [self evaluateAllPlayersForReason:@"prefs-changed"];
        [self writeStatusSnapshotNow];
    });
}

- (void)registerQueuePlayer:(AVQueuePlayer *)player {
    if (![player isKindOfClass:[AVQueuePlayer class]]) {
        return;
    }
    void (^work)(void) = ^{
        if (![self->_players containsObject:player]) {
            [self->_players addObject:player];
            [self appendLog:[NSString stringWithFormat:@"registered AVQueuePlayer %p", player] force:NO];
        }
        [self ensureHeartbeatRunning];
        [self scheduleEvaluateForReason:@"player-register"];
    };
    if ([NSThread isMainThread]) {
        work();
    } else {
        dispatch_async(dispatch_get_main_queue(), work);
    }
}

- (void)linkMPAVItem:(id)mpItem toPlayerItem:(nullable AVPlayerItem *)playerItem {
    if (!mpItem || !playerItem || ![playerItem isKindOfClass:[AVPlayerItem class]]) {
        return;
    }
    [_cacheLock lock];
    [_playerItemToMPItem setObject:mpItem forKey:playerItem];
    [_cacheLock unlock];
    AMCFGetItemState(playerItem).trackInfoDirty = YES;
    [self scheduleEvaluateForReason:@"mpitem-linked"];
}

- (NSString *)cacheKeyForTitle:(nullable NSString *)title artist:(nullable NSString *)artist {
    NSString *t = [title isKindOfClass:[NSString class]]
        ? [[title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString]
        : @"";
    if (t.length == 0) {
        return @"";
    }
    NSString *a = [artist isKindOfClass:[NSString class]]
        ? [[artist stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString]
        : @"";
    return [NSString stringWithFormat:@"%@|%@", t, a];
}

- (void)storeLyricBoundsFirst:(double)firstStart last:(double)lastEnd forKey:(NSString *)key {
    if (key.length == 0 || lastEnd <= 0.0) {
        return;
    }
    [_cacheLock lock];
    AMCFLyricBoundsEntry *entry = [[AMCFLyricBoundsEntry alloc] init];
    entry.firstLyricStart = firstStart;
    entry.lastLyricEnd = lastEnd;
    _lyricCache[key] = entry;
    [_lyricCacheOrder removeObject:key];
    [_lyricCacheOrder addObject:key];
    while (_lyricCacheOrder.count > 64) {
        NSString *evict = _lyricCacheOrder.firstObject;
        [_lyricCacheOrder removeObjectAtIndex:0];
        if (evict) {
            [_lyricCache removeObjectForKey:evict];
        }
    }
    [_cacheLock unlock];
}

- (nullable AMCFLyricBoundsEntry *)cachedLyricBoundsForTitle:(nullable NSString *)title artist:(nullable NSString *)artist {
    NSString *key = [self cacheKeyForTitle:title artist:artist];
    if (key.length == 0) {
        return nil;
    }
    [_cacheLock lock];
    AMCFLyricBoundsEntry *entry = _lyricCache[key];
    [_cacheLock unlock];
    return entry;
}

- (void)prefetchLyricsIfNeededForPlayerItem:(nullable AVPlayerItem *)item info:(nullable AMCFTrackInfo *)info {
    if (!_settings.enabled || _settings.mode != AMCFCrossfadeModeAuto || !item || !info) {
        return;
    }
    if (info.lastLyricEnd > 0.0) {
        return;
    }
    NSString *key = [self cacheKeyForTitle:info.title artist:info.artist];
    if (key.length == 0) {
        return;
    }
    if ([self cachedLyricBoundsForTitle:info.title artist:info.artist] != nil) {
        return;
    }

    [_cacheLock lock];
    BOOL alreadyAttempted = [_lyricsPrefetchAttempted containsObject:key];
    id mpItem = [_playerItemToMPItem objectForKey:item];
    if (!alreadyAttempted && mpItem) {
        if (_lyricsPrefetchAttempted.count >= 256) {
            [_lyricsPrefetchAttempted removeAllObjects];
        }
        [_lyricsPrefetchAttempted addObject:key];
    }
    [_cacheLock unlock];

    if (alreadyAttempted || !mpItem) {
        return;
    }

    long long adamID = AMCFExtractAdamIDFromMPAVItem(mpItem);
    Class opClass = NSClassFromString(@"MPStoreLyricsRequestOperation");
    if (adamID <= 0 || !opClass) {
        [self appendLog:[NSString stringWithFormat:@"TTML_PREFETCH_MISS key=%@ adamID=%lld err=no-adam-id-or-op",
                         key, adamID]
                  force:YES];
        return;
    }

    NSOperation<AMCFStoreLyricsRequestOperationProtocol> *op = [[opClass alloc] init];
    if (![op respondsToSelector:@selector(setSongAdamID:)] ||
        ![op respondsToSelector:@selector(setResponseHandler:)]) {
        [self appendLog:[NSString stringWithFormat:@"TTML_PREFETCH_MISS key=%@ adamID=%lld err=missing-op-selectors",
                         key, adamID]
                  force:YES];
        return;
    }

    double expectedDuration = info.duration;
    [op setSongAdamID:adamID];

    __weak typeof(self) weakSelf = self;
    [op setResponseHandler:^(id<AMCFStoreLyricsResponseProtocol> response, NSError *error) {
        NSString *ttml = AMCFExtractTTMLFromLyricsResponse(response);
        if (ttml.length == 0) {
            NSString *clsName = response ? (NSStringFromClass([response class]) ?: @"unknown") : @"nil";
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf appendLog:[NSString stringWithFormat:@"TTML_PREFETCH_MISS key=%@ adamID=%lld cls=%@ err=%@",
                                     key, adamID, clsName, error.localizedDescription ?: @"empty"]
                              force:YES];
            });
            return;
        }

        NSString *ttmlCopy = [ttml copy];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            double firstStart = -1.0;
            double lastEnd = -1.0;
            BOOL ok = AMCFExtractLyricBoundsFromTTML(ttmlCopy, &firstStart, &lastEnd);
            NSString *tailDiag = AMCFDescribeTTMLTailForDiagnostics(ttmlCopy);

            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) {
                    return;
                }
                if (!ok || lastEnd <= 0.0) {
                    [strongSelf appendLog:[NSString stringWithFormat:@"TTML_PREFETCH_MISS key=%@ adamID=%lld err=unparsed %@",
                                           key, adamID, tailDiag]
                                    force:YES];
                    return;
                }
                if (expectedDuration > 0.0 && lastEnd > expectedDuration + 10.0) {
                    [strongSelf appendLog:[NSString stringWithFormat:@"TTML_PREFETCH_MISMATCH key=%@ adamID=%lld last=%.2fs dur=%.1fs",
                                           key, adamID, lastEnd, expectedDuration]
                                    force:YES];
                    return;
                }
                [strongSelf storeLyricBoundsFirst:firstStart last:lastEnd forKey:key];
                for (AVQueuePlayer *p in [strongSelf->_players allObjects]) {
                    for (AVPlayerItem *it in p.items) {
                        AMCFGetItemState(it).trackInfoDirty = YES;
                    }
                }
                strongSelf->_lastLoggedPairKey = nil;
                [strongSelf appendLog:[NSString stringWithFormat:@"TTML_TAIL[prefetch] key=%@ adamID=%lld first=%.2fs last=%.2fs %@",
                                       key, adamID, firstStart, lastEnd, tailDiag]
                                force:YES];
                [strongSelf scheduleEvaluateForReason:@"ttml-prefetched"];
                [strongSelf scheduleStatusSnapshotFlushAfter:0.6];
            });
        });
    }];

    [_lyricsPrefetchQueue addOperation:op];
}

- (void)recordTTML:(nullable NSString *)ttml {
    if (ttml.length == 0) {
        return;
    }
    NSString *ttmlCopy = [ttml copy];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        double firstStart = -1.0;
        double lastEnd = -1.0;
        if (!AMCFExtractLyricBoundsFromTTML(ttmlCopy, &firstStart, &lastEnd)) {
            return;
        }
        NSString *tailDiag = AMCFDescribeTTMLTailForDiagnostics(ttmlCopy);

        dispatch_async(dispatch_get_main_queue(), ^{
        NSString *title = nil;
        NSString *artist = nil;

        AVQueuePlayer *musicPlayer = [self primaryMusicPlayer];
        AVPlayerItem *current = musicPlayer.currentItem;
        if (current) {
            [self->_cacheLock lock];
            id mpItem = [self->_playerItemToMPItem objectForKey:current];
            [self->_cacheLock unlock];
            if (mpItem) {
                if ([mpItem respondsToSelector:@selector(mainTitle)]) {
                    title = [mpItem mainTitle];
                }
                if ([mpItem respondsToSelector:@selector(artist)]) {
                    artist = [mpItem artist];
                }
            }
        }

        if (title.length == 0) {
            NSDictionary *info = [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo;
            if ([info[MPMediaItemPropertyTitle] isKindOfClass:[NSString class]]) {
                title = info[MPMediaItemPropertyTitle];
            }
            if ([info[MPMediaItemPropertyArtist] isKindOfClass:[NSString class]]) {
                artist = info[MPMediaItemPropertyArtist];
            }
        }

        NSString *key = [self cacheKeyForTitle:title artist:artist];
        if (key.length > 0) {
            [self storeLyricBoundsFirst:firstStart last:lastEnd forKey:key];
            for (AVQueuePlayer *p in [self->_players allObjects]) {
                for (AVPlayerItem *it in p.items) {
                    AMCFGetItemState(it).trackInfoDirty = YES;
                }
            }
            [self appendLog:[NSString stringWithFormat:@"TTML_TAIL[setTTML] key=%@ first=%.2fs last=%.2fs %@",
                             key, firstStart, lastEnd, tailDiag]
                      force:YES];
            [self scheduleEvaluateForReason:@"ttml-updated"];
            [self scheduleStatusSnapshotFlushAfter:0.6];
        }
        });
    });
}

- (void)ensureHeartbeatRunning {
    if (_heartbeatTimer && _heartbeatTimer.isValid) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    _heartbeatTimer = [NSTimer scheduledTimerWithTimeInterval:0.08
                                                      repeats:YES
                                                        block:^(NSTimer *timer) {
        [weakSelf heartbeatTick];
    }];
}

- (void)scheduleEvaluateForReason:(NSString *)reason {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self scheduleEvaluateForReason:reason];
        });
        return;
    }
    if (_evaluatePending) {
        return;
    }
    _evaluatePending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_evaluatePending = NO;
        [self evaluateAllPlayersForReason:reason];
    });
}

- (void)heartbeatTick {
    CFTimeInterval now = CACurrentMediaTime();
    double gapMs = (_lastHeartbeatWallTime > 0.0) ? ((now - _lastHeartbeatWallTime) * 1000.0) : 0.0;
    _lastHeartbeatWallTime = now;

    BOOL anyPlaying = NO;
    double trackedRem = -999.0;
    BOOL trackedExpectingAdv = NO;
    NSArray<AVQueuePlayer *> *players = [_players allObjects];
    for (AVQueuePlayer *player in players) {
        if (player.rate > 0.0f && [self isMusicAudioPlayer:player]) {
            anyPlaying = YES;
            AVPlayerItem *cur = player.currentItem;
            if (cur) {
                AMCFItemState *itemState = AMCFGetItemState(cur);
                AMCFPlayerState *pState = AMCFGetPlayerState(player);
                trackedExpectingAdv = pState.expectingEarlyAdvance;
                double curSec = CMTimeGetSeconds(cur.currentTime);
                if (isfinite(curSec) && curSec >= 0.0) {
                    if (_lastOutgoingDuration > 0.0) {
                        trackedRem = _lastOutgoingDuration - curSec;
                    }
                    if (curSec > itemState.maxReachedTime) {
                        itemState.maxReachedTime = curSec;
                    }
                    if (itemState.introFadeDuration > 0.0 && !itemState.introFadeCleared) {
                        BOOL pastIntro = (curSec >= itemState.introFadeDuration + 0.35);
                        BOOL scrubbedBackAfterIntro = (itemState.maxReachedTime >= itemState.introFadeDuration + 0.35 && curSec < itemState.introFadeDuration);
                        if (pastIntro || scrubbedBackAfterIntro) {
                            itemState.introFadeCleared = YES;
                            itemState.introFadeDuration = 0.0;
                            pState.isOverlapping = NO;
                            [self appendLog:[NSString stringWithFormat:@"cleared intro ramp at %.2fs (past=%d scrub=%d)", curSec, pastIntro, scrubbedBackAfterIntro] force:NO];
                            [self evaluatePlayer:player reason:@"intro-complete"];
                        }
                    }
                }
            }
        }
    }
    if (gapMs > 160.0 && anyPlaying && (_tailPlaybackActive || (trackedRem >= -2.0 && trackedRem <= 18.0))) {
        [self appendLog:[NSString stringWithFormat:@"MAIN_STALL rem=-%.2fs gap=%.1fms tailActive=%d expectingAdv=%d",
                         trackedRem, gapMs, _tailPlaybackActive, trackedExpectingAdv]
                  force:YES];
        [self scheduleStatusSnapshotFlushAfter:0.6];
    }
    if (anyPlaying) {
        [self evaluateAllPlayersForReason:@"heartbeat"];
    }
}

- (BOOL)isMusicAudioPlayer:(AVQueuePlayer *)player {
    if (![player isKindOfClass:[AVQueuePlayer class]]) {
        return NO;
    }
    if (player.isMuted || player.actionAtItemEnd != AVPlayerActionAtItemEndAdvance) {
        return NO;
    }

    AMCFPlayerState *pState = AMCFGetPlayerState(player);
    AVPlayerItem *first = player.currentItem ?: player.items.firstObject;
    if (!first) {
        return pState.isMusicAudioPlayer;
    }

    CGSize presSize = first.presentationSize;
    if (presSize.width > 1.0 && presSize.height > 1.0) {
        pState.isMusicAudioPlayer = NO;
        return NO;
    }

    [_cacheLock lock];
    id mpItem = [_playerItemToMPItem objectForKey:first];
    [_cacheLock unlock];
    if (mpItem) {
        pState.isMusicAudioPlayer = YES;
        return YES;
    }

    double dur = [self resolvedDurationForPlayerItem:first mpItem:nil];
    if (dur >= 12.0) {
        pState.isMusicAudioPlayer = YES;
        return YES;
    }
    return pState.isMusicAudioPlayer;
}

- (nullable AVQueuePlayer *)primaryMusicPlayer {
    for (AVQueuePlayer *player in [_players allObjects]) {
        if ([self isMusicAudioPlayer:player]) {
            return player;
        }
    }
    return nil;
}

- (double)resolvedDurationForPlayerItem:(AVPlayerItem *)item mpItem:(nullable id)mpItem {
    double dur = 0.0;
    if (item) {
        CMTime itemDur = item.duration;
        if (CMTIME_IS_NUMERIC(itemDur)) {
            double s = CMTimeGetSeconds(itemDur);
            if (isfinite(s) && s > 0.0) {
                dur = s;
            }
        }
        AMCFItemState *itemState = AMCFGetItemState(item);
        if (!itemState.tweakManagedForwardEndTime) {
            CMTime fwdEnd = item.forwardPlaybackEndTime;
            if (CMTIME_IS_NUMERIC(fwdEnd)) {
                double e = CMTimeGetSeconds(fwdEnd);
                if (isfinite(e) && e > 0.0 && (dur <= 0.0 || e < dur)) {
                    dur = e;
                }
            }
        }
    }

    if (dur <= 0.0 && mpItem) {
        @try {
            if ([mpItem respondsToSelector:@selector(durationIfAvailable)]) {
                double d = [mpItem durationIfAvailable];
                if (isfinite(d) && d > 0.0) {
                    dur = d;
                }
            } else if ([mpItem respondsToSelector:@selector(durationIsValid)] &&
                       [mpItem durationIsValid] &&
                       [mpItem respondsToSelector:@selector(durationInSeconds)]) {
                double d = [mpItem durationInSeconds];
                if (isfinite(d) && d > 0.0) {
                    dur = d;
                }
            }
        } @catch (NSException *exception) {
        }
    }
    return dur;
}

- (AMCFTrackInfo *)buildTrackInfoForPlayerItem:(AVPlayerItem *)item {
    AMCFItemState *itemState = AMCFGetItemState(item);

    [_cacheLock lock];
    id mpItem = [_playerItemToMPItem objectForKey:item];
    [_cacheLock unlock];

    double liveDuration = [self resolvedDurationForPlayerItem:item mpItem:mpItem];
    BOOL liveSpatialKnown = NO;
    BOOL liveSpatial = AMCFDetectSpatialAudioForItem(item, mpItem, &liveSpatialKnown);
    if (itemState.cachedTrackInfo && !itemState.trackInfoDirty &&
        fabs(liveDuration - itemState.cachedTrackDuration) < 0.5) {
        if (itemState.cachedTrackInfo.lastLyricEnd > 0.0 ||
            [self cachedLyricBoundsForTitle:itemState.cachedTrackInfo.title
                                     artist:itemState.cachedTrackInfo.artist] == nil) {
            if (itemState.cachedTrackInfo.isSpatialAudio != liveSpatial ||
                itemState.cachedTrackInfo.spatialMetadataKnown != liveSpatialKnown) {
                itemState.cachedTrackInfo.isSpatialAudio = liveSpatial;
                itemState.cachedTrackInfo.spatialMetadataKnown = liveSpatialKnown;
                _lastLoggedPairKey = nil;
            }
            return itemState.cachedTrackInfo;
        }
    }

    AMCFTrackInfo *info = [[AMCFTrackInfo alloc] init];
    info.duration = liveDuration;
    info.isSpatialAudio = liveSpatial;
    info.spatialMetadataKnown = liveSpatialKnown;

    if (mpItem) {
        @try {
            if ([mpItem respondsToSelector:@selector(mainTitle)]) {
                info.title = [mpItem mainTitle];
            }
            if ([mpItem respondsToSelector:@selector(artist)]) {
                info.artist = [mpItem artist];
            }
            if ([mpItem respondsToSelector:@selector(album)]) {
                info.albumTitle = [mpItem album];
            }
            if ([mpItem respondsToSelector:@selector(albumTrackNumber)]) {
                info.trackNumber = (NSInteger)[mpItem albumTrackNumber];
            }
            if ([mpItem respondsToSelector:@selector(discNumber)]) {
                info.discNumber = (NSInteger)[mpItem discNumber];
            }

            long long albumStoreID = [mpItem respondsToSelector:@selector(albumStoreID)] ? [mpItem albumStoreID] : 0;
            unsigned long long albumPersistID = [mpItem respondsToSelector:@selector(albumPersistentID)] ? [mpItem albumPersistentID] : 0;
            NSString *cloudAlbumID = [mpItem respondsToSelector:@selector(cloudAlbumID)] ? [mpItem cloudAlbumID] : nil;

            if (albumStoreID > 0) {
                info.albumID = [NSString stringWithFormat:@"store:%lld", albumStoreID];
            } else if ([cloudAlbumID isKindOfClass:[NSString class]] && cloudAlbumID.length > 0) {
                info.albumID = [NSString stringWithFormat:@"cloud:%@", cloudAlbumID];
            } else if (albumPersistID > 0) {
                info.albumID = [NSString stringWithFormat:@"lib:%llu", albumPersistID];
            }

            if ([mpItem respondsToSelector:@selector(modelGenericObject)]) {
                id genericObj = [mpItem modelGenericObject];
                if (genericObj && [genericObj respondsToSelector:@selector(anyObject)]) {
                    id modelObj = ((id (*)(id, SEL))objc_msgSend)(genericObj, @selector(anyObject));
                    if (modelObj && [modelObj respondsToSelector:@selector(lyrics)]) {
                        id lyrics = ((id (*)(id, SEL))objc_msgSend)(modelObj, @selector(lyrics));
                        if (lyrics && [lyrics respondsToSelector:@selector(TTML)]) {
                            NSString *ttml = ((NSString * (*)(id, SEL))objc_msgSend)(lyrics, @selector(TTML));
                            double firstStart = -1.0;
                            double lastEnd = -1.0;
                            if (AMCFExtractLyricBoundsFromTTML(ttml, &firstStart, &lastEnd)) {
                                info.firstLyricStart = firstStart;
                                info.lastLyricEnd = lastEnd;
                                NSString *key = [self cacheKeyForTitle:info.title artist:info.artist];
                                AMCFLyricBoundsEntry *existing = [self cachedLyricBoundsForTitle:info.title artist:info.artist];
                                BOOL shouldLog = (lastEnd > 0.0 && (!existing || fabs(existing.lastLyricEnd - lastEnd) > 0.05));
                                [self storeLyricBoundsFirst:firstStart last:lastEnd forKey:key];
                                if (shouldLog) {
                                    NSString *tailDiag = AMCFDescribeTTMLTailForDiagnostics(ttml);
                                    [self appendLog:[NSString stringWithFormat:@"TTML_TAIL[model] key=%@ first=%.2fs last=%.2fs %@",
                                                     key.length > 0 ? key : @"-", firstStart, lastEnd, tailDiag]
                                              force:YES];
                                    [self scheduleStatusSnapshotFlushAfter:0.6];
                                }
                            }
                        }
                    }
                }
            }
        } @catch (NSException *exception) {
        }
    }

    if (info.lastLyricEnd <= 0.0) {
        AMCFLyricBoundsEntry *cached = [self cachedLyricBoundsForTitle:info.title artist:info.artist];
        if (cached) {
            info.firstLyricStart = cached.firstLyricStart;
            info.lastLyricEnd = cached.lastLyricEnd;
        }
    }

    itemState.cachedTrackInfo = info;
    itemState.cachedTrackDuration = info.duration;
    itemState.trackInfoDirty = NO;
    return info;
}

- (AMCFPlaybackContext *)currentPlaybackContextForPlayer:(AVQueuePlayer *)player {
    AMCFPlaybackContext *ctx = [[AMCFPlaybackContext alloc] init];
    ctx.isExternalPlayback = player.isExternalPlaybackActive;

    Class defaultsCls = NSClassFromString(@"MPPlaybackUserDefaults");
    if (defaultsCls && [defaultsCls respondsToSelector:@selector(standardUserDefaults)]) {
        id defaults = ((id (*)(id, SEL))objc_msgSend)(defaultsCls, @selector(standardUserDefaults));
        if ([defaults respondsToSelector:@selector(musicShuffleType)]) {
            MPShuffleType shuffle = [defaults musicShuffleType];
            ctx.isShuffle = (shuffle != MPShuffleTypeOff);
        }
        if ([defaults respondsToSelector:@selector(musicRepeatType)]) {
            MPRepeatType repeatType = [defaults musicRepeatType];
            ctx.isRepeatOne = (repeatType == MPRepeatTypeOne);
        }
    }
    return ctx;
}

- (void)applyAdvanceCMTime:(CMTime)target toItem:(AVPlayerItem *)item {
    if (!item || ![item respondsToSelector:@selector(setAdvanceTimeForOverlappedPlayback:)]) {
        return;
    }
    AMCFItemState *state = AMCFGetItemState(item);
    CMTime current = [item respondsToSelector:@selector(advanceTimeForOverlappedPlayback)]
        ? ((CMTime (*)(id, SEL))objc_msgSend)(item, @selector(advanceTimeForOverlappedPlayback))
        : kCMTimeInvalid;

    double targetSec = CMTIME_IS_NUMERIC(target) ? CMTimeGetSeconds(target) : -1.0;
    if (!CMTIME_IS_NUMERIC(target) || !isfinite(targetSec) || targetSec <= 0.5) {
        BOOL wasSet = [item respondsToSelector:@selector(advanceTimeForOverlappedPlaybackWasSet)]
            ? [item advanceTimeForOverlappedPlaybackWasSet]
            : CMTIME_IS_VALID(current);
        if (CMTIME_IS_VALID(current) || wasSet) {
            @try {
                ((void (*)(id, SEL, CMTime))objc_msgSend)(item, @selector(setAdvanceTimeForOverlappedPlayback:), kCMTimeInvalid);
            } @catch (NSException *exception) {
                [self appendLog:[NSString stringWithFormat:@"clearAdvanceTime exception: %@", exception.reason] force:YES];
            }
        }
        state.hasScheduledAdvance = NO;
        state.scheduledAdvanceSeconds = 0.0;
        return;
    }

    if (CMTIME_IS_NUMERIC(current) && fabs(CMTimeGetSeconds(current) - targetSec) < 0.02) {
        state.hasScheduledAdvance = YES;
        state.scheduledAdvanceSeconds = targetSec;
        return;
    }
    @try {
        ((void (*)(id, SEL, CMTime))objc_msgSend)(item, @selector(setAdvanceTimeForOverlappedPlayback:), target);
        state.hasScheduledAdvance = YES;
        state.scheduledAdvanceSeconds = targetSec;
    } @catch (NSException *exception) {
        [self appendLog:[NSString stringWithFormat:@"setAdvanceTime exception: %@", exception.reason] force:YES];
    }
}

- (void)appendRampForStyle:(AMCFCurveStyle)style
                  isFadeIn:(BOOL)isFadeIn
              startSeconds:(double)startSeconds
           durationSeconds:(double)durationSeconds
              toParameters:(AVMutableAudioMixInputParameters *)params {
    if (durationSeconds <= 0.0 || !params) {
        return;
    }

    if (style == AMCFCurveStyleEqualPower) {
        SEL pubSel = @selector(setVolumeRampFromStartVolume:toEndVolume:timeRange:rampMode:);
        SEL privSel = @selector(_setVolumeRampFromStartVolume:toEndVolume:timeRange:rampMode:);
        SEL rampSel = [params respondsToSelector:pubSel] ? pubSel : ([params respondsToSelector:privSel] ? privSel : NULL);
        if (rampSel) {
            CMTimeRange range = CMTimeRangeMake(CMTimeMakeWithSeconds(startSeconds, 600),
                                                CMTimeMakeWithSeconds(durationSeconds, 600));
            float startVol = isFadeIn ? 0.0f : 1.0f;
            float endVol = isFadeIn ? 1.0f : 0.0f;
            ((void (*)(id, SEL, float, float, CMTimeRange, NSInteger))objc_msgSend)(
                params, rampSel, startVol, endVol, range, 1);
            return;
        }
    }

    static const NSUInteger kSegments = 24;
    AMCFRampSegment segments[kSegments];
    AMCFGenerateRampSegments(style, isFadeIn, kSegments, segments);

    const CMTimeValue startTickBase = llround(startSeconds * 600.0);
    const CMTimeValue endTickBase = llround((startSeconds + durationSeconds) * 600.0);
    const CMTimeValue totalTicks = endTickBase - startTickBase;
    if (totalTicks <= 0) {
        return;
    }

    CMTimeValue prevTick = startTickBase;
    for (NSUInteger i = 0; i < kSegments; i++) {
        CMTimeValue nextTick = (i == kSegments - 1)
            ? endTickBase
            : startTickBase + llround((double)totalTicks * (segments[i].normalizedStart + segments[i].normalizedDuration));
        if (nextTick <= prevTick) {
            nextTick = MIN(endTickBase, prevTick + 1);
        }
        if (nextTick <= prevTick) {
            continue;
        }
        CMTimeRange segRange = CMTimeRangeMake(CMTimeMake(prevTick, 600), CMTimeMake(nextTick - prevTick, 600));
        [params setVolumeRampFromStartVolume:segments[i].startVolume
                                 toEndVolume:segments[i].endVolume
                                   timeRange:segRange];
        prevTick = nextTick;
    }
}

- (void)applyManagedForwardEndTime:(CMTime)endTime toItem:(AVPlayerItem *)item {
    if (!item) {
        return;
    }
    AMCFItemState *state = AMCFGetItemState(item);
    CMTime current = item.forwardPlaybackEndTime;
    double targetSec = CMTIME_IS_NUMERIC(endTime) ? CMTimeGetSeconds(endTime) : -1.0;

    if (!CMTIME_IS_NUMERIC(endTime) || !isfinite(targetSec) || targetSec <= 0.2) {
        if (state.tweakManagedForwardEndTime) {
            @try {
                item.forwardPlaybackEndTime = kCMTimeInvalid;
            } @catch (NSException *exception) {
                [self appendLog:[NSString stringWithFormat:@"clearForwardEndTime exception: %@", exception.reason] force:YES];
            }
            state.tweakManagedForwardEndTime = NO;
        }
        return;
    }

    if (CMTIME_IS_NUMERIC(current) && fabs(CMTimeGetSeconds(current) - targetSec) < 0.02) {
        state.tweakManagedForwardEndTime = YES;
        return;
    }

    CFTimeInterval t0 = CACurrentMediaTime();
    @try {
        item.forwardPlaybackEndTime = endTime;
        state.tweakManagedForwardEndTime = YES;
    } @catch (NSException *exception) {
        [self appendLog:[NSString stringWithFormat:@"setForwardEndTime exception: %@", exception.reason] force:YES];
    }
    double mainMs = (CACurrentMediaTime() - t0) * 1000.0;
    double curSec = CMTimeGetSeconds(item.currentTime);
    double rem = (_lastOutgoingDuration > 0.0 && isfinite(curSec)) ? (_lastOutgoingDuration - curSec) : 0.0;
    [self appendLog:[NSString stringWithFormat:@"T_FWD_END rem=-%.2fs main_dt=%.1fms target=%.2fs",
                     rem, mainMs, targetSec]
              force:YES];
}

- (void)stopTailPlayerForReason:(NSString *)reason {
    if (_tailFadeTimer) {
        [_tailFadeTimer invalidate];
        _tailFadeTimer = nil;
    }
    BOOL wasActive = _tailPlaybackActive || _tailPrestartStarted || (_tailItem != nil);
    _tailPlaybackActive = NO;
    _tailPrestartStarted = NO;
    _tailFadeArmed = NO;
    _tailItem = nil;

    AVPlayer *tp = _tailPlayer;
    if (tp && _tailQueue) {
        dispatch_async(_tailQueue, ^{
            @try {
                [tp pause];
                tp.volume = 0.0f;
                [tp replaceCurrentItemWithPlayerItem:nil];
            } @catch (NSException *exception) {
            }
        });
    }
    if (wasActive && reason.length > 0) {
        [self appendLog:[NSString stringWithFormat:@"tailPlayer stopped (%@)", reason] force:NO];
    }
    if ([reason isEqualToString:@"fade-complete"]) {
        [self scheduleStatusSnapshotFlushAfter:0.6];
    }
}

- (void)pollTailPrewarmForItem:(AVPlayerItem *)copyItem
                 outgoingState:(AMCFItemState *)state
                  startSeconds:(double)startSec
                        player:(AVQueuePlayer *)musicPlayer
                 waitStartTime:(CFTimeInterval)waitStartTime
                      deadline:(CFTimeInterval)deadline {
    if (_tailItem != copyItem) {
        state.tailPrewarmInFlight = NO;
        return;
    }
    if (copyItem.status == AVPlayerItemStatusFailed || copyItem.error != nil) {
        state.tailPrewarmInFlight = NO;
        state.tailPrewarmFailed = YES;
        [self appendLog:@"tailPlayer item status failed" force:YES];
        [self stopTailPlayerForReason:@"item-failed"];
        [self evaluatePlayer:musicPlayer reason:@"tail-item-failed"];
        return;
    }
    if (copyItem.status != AVPlayerItemStatusReadyToPlay) {
        if (CACurrentMediaTime() >= deadline) {
            state.tailPrewarmInFlight = NO;
            state.tailPrewarmFailed = YES;
            [self appendLog:@"tailPlayer ready timeout" force:YES];
            [self stopTailPlayerForReason:@"ready-timeout"];
            [self evaluatePlayer:musicPlayer reason:@"tail-ready-timeout"];
            return;
        }
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf pollTailPrewarmForItem:copyItem
                               outgoingState:state
                                startSeconds:startSec
                                      player:musicPlayer
                               waitStartTime:waitStartTime
                                    deadline:deadline];
        });
        return;
    }

    double waitMs = (CACurrentMediaTime() - waitStartTime) * 1000.0;
    [self appendLog:[NSString stringWithFormat:@"T_READY wait_dt=%.1fms", waitMs] force:YES];

    __weak typeof(self) weakSelf = self;
    AVPlayer *tp = _tailPlayer;
    dispatch_async(_tailQueue, ^{
        if (!tp || tp.currentItem != copyItem) {
            dispatch_async(dispatch_get_main_queue(), ^{
                state.tailPrewarmInFlight = NO;
            });
            return;
        }
        CFTimeInterval seekT0 = CACurrentMediaTime();
        CMTime seekTarget = CMTimeMake(llround(startSec * 1000.0), 1000);
        [tp seekToTime:seekTarget
       toleranceBefore:kCMTimeZero
        toleranceAfter:kCMTimeZero
     completionHandler:^(BOOL seekOK) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            double seekMs = (CACurrentMediaTime() - seekT0) * 1000.0;
            [strongSelf appendLog:[NSString stringWithFormat:@"T_SEEK_DONE seek_dt=%.1fms ok=%d", seekMs, seekOK] force:YES];
            if (!seekOK || copyItem.status != AVPlayerItemStatusReadyToPlay || copyItem.error != nil) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (strongSelf->_tailItem != copyItem) {
                        state.tailPrewarmInFlight = NO;
                        return;
                    }
                    state.tailPrewarmInFlight = NO;
                    state.tailPrewarmFailed = YES;
                    [strongSelf appendLog:@"tailPlayer seek failed" force:YES];
                    [strongSelf stopTailPlayerForReason:@"seek-failed"];
                    [strongSelf evaluatePlayer:musicPlayer reason:@"tail-seek-failed"];
                });
                return;
            }
            dispatch_async(strongSelf->_tailQueue, ^{
                if (tp.currentItem != copyItem) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        state.tailPrewarmInFlight = NO;
                    });
                    return;
                }
                CFTimeInterval prerollT0 = CACurrentMediaTime();
                [tp prerollAtRate:1.0 completionHandler:^(BOOL prerollOK) {
                    double prerollMs = (CACurrentMediaTime() - prerollT0) * 1000.0;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        __strong typeof(weakSelf) innerSelf = weakSelf;
                        if (!innerSelf || innerSelf->_tailItem != copyItem) {
                            state.tailPrewarmInFlight = NO;
                            return;
                        }
                        [innerSelf appendLog:[NSString stringWithFormat:@"T_PREROLL_DONE preroll_dt=%.1fms ok=%d", prerollMs, prerollOK] force:YES];
                        state.tailPrewarmInFlight = NO;
                        if (prerollOK && copyItem.status == AVPlayerItemStatusReadyToPlay && copyItem.error == nil) {
                            state.tailPrewarmReady = YES;
                            [innerSelf appendLog:[NSString stringWithFormat:@"tailPlayer prewarm ready @ %.1fs", startSec] force:YES];
                        } else {
                            state.tailPrewarmFailed = YES;
                            [innerSelf appendLog:@"tailPlayer preroll failed" force:YES];
                            [innerSelf stopTailPlayerForReason:@"preroll-failed"];
                        }
                        [innerSelf evaluatePlayer:musicPlayer reason:@"tail-prewarm-result"];
                        [innerSelf scheduleStatusSnapshotFlushAfter:0.6];
                    });
                }];
            });
        }];
    });
}

- (void)prewarmTailForItem:(AVPlayerItem *)outgoing
                 atSeconds:(double)prestartSec
                 fadeStart:(double)fadeStart
              fadeDuration:(double)fadeDuration
                curveStyle:(AMCFCurveStyle)curveStyle
                    player:(AVQueuePlayer *)musicPlayer {
    AMCFItemState *state = AMCFGetItemState(outgoing);
    state.tailPrewarmAttempted = YES;
    state.tailPrewarmInFlight = YES;
    state.tailPrewarmReady = NO;
    state.tailPrestarted = NO;

    double outCur = CMTimeGetSeconds(outgoing.currentTime);
    double rem = (_lastOutgoingDuration > 0.0 && isfinite(outCur)) ? (_lastOutgoingDuration - outCur) : 0.0;
    [self appendLog:[NSString stringWithFormat:@"T_PREWARM_START rem=-%.2fs targetPrestart=%.2fs", rem, prestartSec] force:YES];

    [self stopTailPlayerForReason:@"new-prewarm"];

    id audioSession = nil;
    if ([musicPlayer respondsToSelector:@selector(audioSession)]) {
        @try {
            audioSession = [musicPlayer audioSession];
        } @catch (NSException *exception) {
            audioSession = nil;
        }
    }
    BOOL hasOutgoingSpatialMask = [outgoing respondsToSelector:@selector(allowedAudioSpatializationFormats)];
    AVAudioSpatializationFormats outgoingSpatialMask = hasOutgoingSpatialMask
        ? outgoing.allowedAudioSpatializationFormats
        : AVAudioSpatializationFormatMultichannel;

    __weak typeof(self) weakSelf = self;
    dispatch_async(_tailQueue, ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }

        CFTimeInterval copyT0 = CACurrentMediaTime();
        AVPlayerItem *copyItem = nil;
        @try {
            copyItem = [outgoing copy];
        } @catch (NSException *exception) {
            copyItem = nil;
        }
        if (!copyItem) {
            dispatch_async(dispatch_get_main_queue(), ^{
                state.tailPrewarmInFlight = NO;
                state.tailPrewarmFailed = YES;
                [strongSelf appendLog:@"tailPlayer [outgoing copy] returned nil" force:YES];
            });
            return;
        }

        @try {
            copyItem.forwardPlaybackEndTime = kCMTimeInvalid;
            if (hasOutgoingSpatialMask && [copyItem respondsToSelector:@selector(setAllowedAudioSpatializationFormats:)]) {
                copyItem.allowedAudioSpatializationFormats = outgoingSpatialMask;
            }
            if ([copyItem respondsToSelector:@selector(setAutoSwitchAtmosStreamVariants:)]) {
                [copyItem setAutoSwitchAtmosStreamVariants:NO];
            }
            AVMutableAudioMix *tailMix = [AVMutableAudioMix audioMix];
            AVMutableAudioMixInputParameters *tailParams = [AVMutableAudioMixInputParameters audioMixInputParameters];
            [strongSelf appendRampForStyle:curveStyle
                                  isFadeIn:NO
                              startSeconds:fadeStart
                           durationSeconds:MAX(0.5, fadeDuration)
                              toParameters:tailParams];
            tailMix.inputParameters = @[tailParams];
            copyItem.audioMix = tailMix;
        } @catch (NSException *exception) {
        }

        AVPlayer *tp = strongSelf->_tailPlayer;
        if (!tp) {
            tp = [[AVPlayer alloc] init];
            tp.actionAtItemEnd = AVPlayerActionAtItemEndPause;
            tp.automaticallyWaitsToMinimizeStalling = NO;
            strongSelf->_tailPlayer = tp;
        } else {
            tp.automaticallyWaitsToMinimizeStalling = NO;
        }

        if (audioSession && [tp respondsToSelector:@selector(setAudioSession:)]) {
            @try {
                [tp setAudioSession:audioSession];
            } @catch (NSException *exception) {
            }
        }
        tp.muted = NO;
        tp.volume = 0.0f;
        [tp replaceCurrentItemWithPlayerItem:copyItem];
        double copyMs = (CACurrentMediaTime() - copyT0) * 1000.0;
        [strongSelf appendLog:[NSString stringWithFormat:@"T_COPY_DONE bg_dt=%.1fms", copyMs] force:YES];

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) mainSelf = weakSelf;
            if (!mainSelf) {
                return;
            }
            if (musicPlayer.currentItem != outgoing || !state.tailPrewarmAttempted || state.tailPrewarmFailed) {
                state.tailPrewarmInFlight = NO;
                dispatch_async(mainSelf->_tailQueue, ^{
                    @try {
                        [tp pause];
                        if (tp.currentItem == copyItem) {
                            [tp replaceCurrentItemWithPlayerItem:nil];
                        }
                    } @catch (NSException *exception) {
                    }
                });
                return;
            }
            mainSelf->_tailItem = copyItem;
            mainSelf->_tailSeekStartSeconds = prestartSec;
            [mainSelf pollTailPrewarmForItem:copyItem
                               outgoingState:state
                                startSeconds:prestartSec
                                      player:musicPlayer
                               waitStartTime:CACurrentMediaTime()
                                    deadline:CACurrentMediaTime() + 4.0];
        });
    });
}

- (void)silentPrestartTailForState:(AMCFItemState *)outgoingState
                      outgoingItem:(AVPlayerItem *)outgoing
             targetPrestartSeconds:(double)prestartSec {
    if (!outgoingState || !outgoingState.tailPrewarmReady || outgoingState.tailPrestarted) {
        return;
    }
    AVPlayer *tp = _tailPlayer;
    AVPlayerItem *expected = _tailItem;
    if (!tp || !expected) {
        return;
    }
    outgoingState.tailPrestarted = YES;
    _tailPrestartStarted = YES;

    double outCur = CMTimeGetSeconds(outgoing.currentTime);
    double tailCur = CMTimeGetSeconds(expected.currentTime);
    double rem = (_lastOutgoingDuration > 0.0 && isfinite(outCur)) ? (_lastOutgoingDuration - outCur) : 0.0;
    double dt = isfinite(outCur) ? (prestartSec - outCur) : -1.0;
    CMTime hostNow = CMClockGetTime(CMClockGetHostTimeClock());

    __weak typeof(self) weakSelf = self;
    if (isfinite(outCur) && dt >= 0.08 && dt <= 0.65) {
        CMTime startHost = CMTimeAdd(hostNow, CMTimeMakeWithSeconds(dt, 1000));
        [self appendLog:[NSString stringWithFormat:@"T_PRESTART rem=-%.2fs outCur=%.2fs tailCur=%.2fs dt=%+.3fs mode=host-prerolled",
                         rem, outCur, isfinite(tailCur) ? tailCur : -1.0, dt]
                  force:YES];
        dispatch_async(_tailQueue, ^{
            if (tp.currentItem != expected) {
                return;
            }
            CFTimeInterval playT0 = CACurrentMediaTime();
            tp.volume = 0.0f;
            [tp setRate:1.0f time:kCMTimeInvalid atHostTime:startHost];
            double playMs = (CACurrentMediaTime() - playT0) * 1000.0;
            [weakSelf appendLog:[NSString stringWithFormat:@"T_PRESTART_BG bg_play_dt=%.1fms", playMs] force:YES];
        });
    } else {
        double lead = 0.35;
        CMTime startHost = CMTimeAdd(hostNow, CMTimeMakeWithSeconds(lead, 1000));
        double baseOut = (isfinite(outCur) && outCur >= 0.0) ? outCur : MAX(0.0, prestartSec);
        CMTime syncMedia = CMTimeMake(llround((baseOut + lead) * 1000.0), 1000);
        [self appendLog:[NSString stringWithFormat:@"T_PRESTART rem=-%.2fs outCur=%.2fs tailCur=%.2fs dt=%+.3fs mode=host-seek",
                         rem, isfinite(outCur) ? outCur : -1.0, isfinite(tailCur) ? tailCur : -1.0, dt]
                  force:YES];
        dispatch_async(_tailQueue, ^{
            if (tp.currentItem != expected) {
                return;
            }
            CFTimeInterval playT0 = CACurrentMediaTime();
            tp.volume = 0.0f;
            [tp setRate:1.0f time:syncMedia atHostTime:startHost];
            double playMs = (CACurrentMediaTime() - playT0) * 1000.0;
            [weakSelf appendLog:[NSString stringWithFormat:@"T_PRESTART_BG bg_play_dt=%.1fms", playMs] force:YES];
        });
    }
}

- (void)beginTailFadeWithDuration:(double)fadeDur
                       curveStyle:(AMCFCurveStyle)style
                           player:(AVQueuePlayer *)musicPlayer
                         outgoing:(AVPlayerItem *)outgoing
                         incoming:(AVPlayerItem *)incoming {
    if (_tailFadeArmed || !_tailPlayer || !_tailItem) {
        return;
    }
    CFTimeInterval fnT0 = CACurrentMediaTime();
    _tailFadeArmed = YES;
    _tailPlaybackActive = YES;
    _tailFadeDuration = MAX(0.8, fadeDur);
    _tailCurveStyle = style;
    _tailStartTime = CACurrentMediaTime();

    AVPlayer *tp = _tailPlayer;
    AVPlayerItem *expected = _tailItem;
    if (!_tailPrestartStarted) {
        _tailPrestartStarted = YES;
        dispatch_async(_tailQueue, ^{
            if (tp.currentItem != expected) {
                return;
            }
            tp.volume = 1.0f;
            [tp play];
        });
    }

    __weak typeof(self) weakSelf = self;
    __weak AVQueuePlayer *weakMusicPlayer = musicPlayer;
    _tailFadeTimer = [NSTimer timerWithTimeInterval:0.10
                                            repeats:YES
                                              block:^(NSTimer *timer) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_tailPlaybackActive || !strongSelf->_tailPlayer || !strongSelf->_tailItem) {
            [timer invalidate];
            return;
        }
        double elapsed = CACurrentMediaTime() - strongSelf->_tailStartTime;
        AVQueuePlayer *mp = weakMusicPlayer ?: [strongSelf primaryMusicPlayer];
        if (mp) {
            AMCFPlayerState *mps = AMCFGetPlayerState(mp);
            if (mp.rate <= 0.01f && (!mps.expectingEarlyAdvance || elapsed > 1.0)) {
                [strongSelf stopTailPlayerForReason:@"music-paused"];
                return;
            }
        }
        if (elapsed >= 0.45 && elapsed < 0.65) {
            double tailCur = CMTimeGetSeconds(strongSelf->_tailItem.currentTime);
            if (strongSelf->_tailItem.error != nil ||
                !isfinite(tailCur) ||
                tailCur < strongSelf->_tailSeekStartSeconds + 0.05) {
                strongSelf->_tailDRMBlocked = YES;
                [strongSelf appendLog:@"tailPlayer DRM stalled" force:YES];
                [strongSelf stopTailPlayerForReason:@"drm-stalled"];
                return;
            }
        }
        if (elapsed >= strongSelf->_tailFadeDuration + 0.15) {
            [strongSelf appendLog:@"tailPlayer overlap fade complete" force:YES];
            [strongSelf stopTailPlayerForReason:@"fade-complete"];
            return;
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:_tailFadeTimer forMode:NSRunLoopCommonModes];

    double mainMs = (CACurrentMediaTime() - fnT0) * 1000.0;
    double outCur = outgoing ? CMTimeGetSeconds(outgoing.currentTime) : -1.0;
    double tailCur = CMTimeGetSeconds(expected.currentTime);
    double drift = (isfinite(outCur) && isfinite(tailCur)) ? (tailCur - outCur) : 0.0;
    double rem = (_lastOutgoingDuration > 0.0 && isfinite(outCur)) ? (_lastOutgoingDuration - outCur) : 0.0;
    double inBuf = AMCFLoadedBufferDuration(incoming);
    [self appendLog:[NSString stringWithFormat:@"T_FADE_BEGIN rem=-%.2fs main_dt=%.1fms outCur=%.2fs tailCur=%.2fs drift=%+.3fs tailCtrl=%ld inBuf=%.1fs",
                     rem, mainMs, outCur, tailCur, drift, (long)tp.timeControlStatus, inBuf]
              force:YES];
}

- (void)applyAudioMixToItem:(AVPlayerItem *)item
              introDuration:(double)introDuration
                 outroStart:(double)outroStart
              outroDuration:(double)outroDuration
              totalDuration:(double)totalDuration
                 curveStyle:(AMCFCurveStyle)style {
    if (!item) {
        return;
    }
    AMCFItemState *state = AMCFGetItemState(item);

    BOOL hasIntro = (introDuration > 0.0);
    BOOL hasOutro = (outroDuration > 0.0 && totalDuration > 0.2);
    double effectiveOutroStart = hasOutro ? MAX(hasIntro ? introDuration : 0.0, outroStart) : 0.0;
    double effectiveOutro = hasOutro ? MIN(outroDuration, MAX(0.0, totalDuration - effectiveOutroStart)) : 0.0;
    if (effectiveOutro < 0.05) {
        hasOutro = NO;
        effectiveOutro = 0.0;
        effectiveOutroStart = 0.0;
    }

    NSString *sig = [NSString stringWithFormat:@"in=%.2f|os=%.2f|od=%.2f|dur=%.2f|curve=%ld",
                     hasIntro ? introDuration : 0.0,
                     hasOutro ? effectiveOutroStart : 0.0,
                     hasOutro ? effectiveOutro : 0.0,
                     totalDuration,
                     (long)style];
    if ([state.appliedSignature isEqualToString:sig]) {
        return;
    }

    if (!hasIntro && !hasOutro) {
        if (state.tweakManagedAudioMix) {
            item.audioMix = nil;
            state.tweakManagedAudioMix = NO;
        }
        state.outroFadeDuration = 0.0;
        state.appliedSignature = sig;
        return;
    }

    CFTimeInterval mixT0 = CACurrentMediaTime();
    AVMutableAudioMix *mix = [AVMutableAudioMix audioMix];
    AVMutableAudioMixInputParameters *params = [AVMutableAudioMixInputParameters audioMixInputParameters];

    if (hasIntro) {
        [self appendRampForStyle:style
                        isFadeIn:YES
                    startSeconds:0.0
                 durationSeconds:introDuration
                    toParameters:params];
    }
    if (hasOutro) {
        [self appendRampForStyle:style
                        isFadeIn:NO
                    startSeconds:effectiveOutroStart
                 durationSeconds:effectiveOutro
                    toParameters:params];
    }

    mix.inputParameters = @[params];
    item.audioMix = mix;
    state.tweakManagedAudioMix = YES;
    state.outroFadeDuration = effectiveOutro;
    state.appliedSignature = sig;

    double mainMs = (CACurrentMediaTime() - mixT0) * 1000.0;
    double itemCur = CMTimeGetSeconds(item.currentTime);
    double rem = (totalDuration > 0.0 && isfinite(itemCur)) ? (totalDuration - itemCur) : 0.0;
    if (hasOutro) {
        [self appendLog:[NSString stringWithFormat:@"T_OUT_MIX rem=-%.2fs main_dt=%.1fms os=%.2f od=%.2f",
                         rem, mainMs, effectiveOutroStart, effectiveOutro]
                  force:YES];
    } else if (hasIntro) {
        [self appendLog:[NSString stringWithFormat:@"T_IN_MIX rem=-%.2fs main_dt=%.1fms in=%.2f",
                         rem, mainMs, introDuration]
                  force:YES];
    }
}

- (void)restoreSpatialDefaultsOnItem:(nullable AVPlayerItem *)item
                  restoreVariantSwitch:(BOOL)restoreVariant
                         restoreBuffer:(BOOL)restoreBuffer {
    if (!item) {
        return;
    }
    AMCFItemState *state = AMCFGetItemState(item);
    if (state.tweakOverrodeSpatialization) {
        if ([item respondsToSelector:@selector(setAllowedAudioSpatializationFormats:)]) {
            @try {
                item.allowedAudioSpatializationFormats = state.savedSpatializationFormats;
            } @catch (NSException *exception) {
            }
        }
        state.tweakOverrodeSpatialization = NO;
        state.trackInfoDirty = YES;
    }
    if (restoreVariant && state.tweakDisabledAtmosVariantSwitch) {
        if ([item respondsToSelector:@selector(setAutoSwitchAtmosStreamVariants:)]) {
            @try {
                [item setAutoSwitchAtmosStreamVariants:YES];
            } @catch (NSException *exception) {
            }
        }
        state.tweakDisabledAtmosVariantSwitch = NO;
    }
    if (restoreBuffer && state.tweakBoostedForwardBuffer) {
        if ([item respondsToSelector:@selector(setPreferredForwardBufferDuration:)]) {
            @try {
                item.preferredForwardBufferDuration = state.savedForwardBufferDuration;
            } @catch (NSException *exception) {
            }
        }
        state.tweakBoostedForwardBuffer = NO;
    }
}

- (void)applyAtmosPolicyBaseToPlayer:(AVQueuePlayer *)player
                            outgoing:(nullable AVPlayerItem *)outgoing
                            incoming:(nullable AVPlayerItem *)incoming {
    if (!player) {
        return;
    }
    AMCFPlayerState *pState = AMCFGetPlayerState(player);
    AMCFAtmosPolicy policy = _settings.atmosPolicy;
    NSArray<AVPlayerItem *> *items = player.items;

    if (policy == AMCFAtmosPolicyForceStereo) {
        _tweakLockedSampleRate = NO;
        for (AVPlayerItem *it in items) {
            AMCFItemState *st = AMCFGetItemState(it);
            if (!st.tweakOverrodeSpatialization &&
                [it respondsToSelector:@selector(allowedAudioSpatializationFormats)] &&
                [it respondsToSelector:@selector(setAllowedAudioSpatializationFormats:)]) {
                @try {
                    st.savedSpatializationFormats = it.allowedAudioSpatializationFormats;
                    it.allowedAudioSpatializationFormats = AVAudioSpatializationFormatNone;
                    st.tweakOverrodeSpatialization = YES;
                    st.trackInfoDirty = YES;
                } @catch (NSException *exception) {
                }
            }
            if (!st.tweakDisabledAtmosVariantSwitch &&
                [it respondsToSelector:@selector(setAutoSwitchAtmosStreamVariants:)]) {
                @try {
                    [it setAutoSwitchAtmosStreamVariants:NO];
                    st.tweakDisabledAtmosVariantSwitch = YES;
                } @catch (NSException *exception) {
                }
            }
            if (it != player.currentItem && !st.tweakConfiguredStereoFormat) {
                [_cacheLock lock];
                id mpItem = [_playerItemToMPItem objectForKey:it];
                [_cacheLock unlock];
                if (mpItem && [mpItem respondsToSelector:@selector(configureAVPlayerItemWithAudioFormat:forceSpatial:)]) {
                    st.tweakConfiguredStereoFormat = YES;
                    id curFmt = nil;
                    @try {
                        if ([mpItem respondsToSelector:@selector(preferredFormat)]) {
                            curFmt = ((id (*)(id, SEL))objc_msgSend)(mpItem, @selector(preferredFormat));
                        }
                        if (!curFmt && [mpItem respondsToSelector:@selector(preferredAudioAssetTypeSelection)]) {
                            id selObj = ((id (*)(id, SEL))objc_msgSend)(mpItem, @selector(preferredAudioAssetTypeSelection));
                            if (selObj && [selObj respondsToSelector:@selector(format)]) {
                                curFmt = ((id (*)(id, SEL))objc_msgSend)(selObj, @selector(format));
                            }
                        }
                    } @catch (NSException *exception) {
                        curFmt = nil;
                    }
                    if (curFmt && AMCFIsAudioFormatSpatial(curFmt)) {
                        id stereoFmt = AMCFBestStereoFormatFromMPItem(mpItem);
                        if (stereoFmt) {
                            @try {
                                [mpItem configureAVPlayerItemWithAudioFormat:stereoFmt forceSpatial:NO];
                                NSString *title = [mpItem respondsToSelector:@selector(mainTitle)] ? ([mpItem mainTitle] ?: @"-") : @"-";
                                [self appendLog:[NSString stringWithFormat:@"ATMOS_FORCE_STEREO item=«%@»", title] force:YES];
                                st.trackInfoDirty = YES;
                            } @catch (NSException *exception) {
                            }
                        }
                    }
                }
            }
        }
        return;
    }

    if (policy == AMCFAtmosPolicyOptimizeKeep) {
        for (AVPlayerItem *it in items) {
            AMCFItemState *st = AMCFGetItemState(it);
            BOOL canRestoreVariant = (it != incoming) && (!pState.isOverlapping || st.introFadeCleared);
            [self restoreSpatialDefaultsOnItem:it restoreVariantSwitch:canRestoreVariant restoreBuffer:NO];
        }
        if (!_tweakLockedSampleRate) {
            _tweakLockedSampleRate = YES;
            @try {
                [[AVAudioSession sharedInstance] setPreferredSampleRate:48000.0 error:NULL];
                [self appendLog:@"ATMOS_OPT locked preferredSampleRate=48000Hz" force:YES];
            } @catch (NSException *exception) {
            }
        }
        if (incoming && AMCFIsItemStreaming(incoming)) {
            AMCFItemState *inState = AMCFGetItemState(incoming);
            if (!inState.tweakBoostedForwardBuffer &&
                [incoming respondsToSelector:@selector(preferredForwardBufferDuration)] &&
                [incoming respondsToSelector:@selector(setPreferredForwardBufferDuration:)]) {
                @try {
                    inState.savedForwardBufferDuration = incoming.preferredForwardBufferDuration;
                    incoming.preferredForwardBufferDuration = MAX(inState.savedForwardBufferDuration, 12.0);
                    inState.tweakBoostedForwardBuffer = YES;
                } @catch (NSException *exception) {
                }
            }
        }
        return;
    }

    _tweakLockedSampleRate = NO;
    for (AVPlayerItem *it in items) {
        [self restoreSpatialDefaultsOnItem:it restoreVariantSwitch:YES restoreBuffer:YES];
    }
}

- (void)clearManagedMixAndAdvanceForPlayer:(AVQueuePlayer *)player {
    [self stopTailPlayerForReason:@"clear-all"];
    _tweakLockedSampleRate = NO;
    AMCFPlayerState *pState = AMCFGetPlayerState(player);
    pState.expectingEarlyAdvance = NO;
    pState.isOverlapping = NO;
    for (AVPlayerItem *item in player.items) {
        [self applyAdvanceCMTime:kCMTimeInvalid toItem:item];
        [self applyManagedForwardEndTime:kCMTimeInvalid toItem:item];
        [self restoreSpatialDefaultsOnItem:item restoreVariantSwitch:YES restoreBuffer:YES];
        AMCFItemState *state = AMCFGetItemState(item);
        state.introFadeDuration = 0.0;
        state.introFadeCleared = YES;
        state.outroFadeDuration = 0.0;
        state.hasScheduledAdvance = NO;
        state.scheduledAdvanceSeconds = 0.0;
        state.tailPrewarmAttempted = NO;
        state.tailPrewarmInFlight = NO;
        state.tailPrewarmReady = NO;
        state.tailPrestarted = NO;
        state.tailPrewarmFailed = NO;
        state.appliedSignature = nil;
        if (state.tweakManagedAudioMix) {
            item.audioMix = nil;
            state.tweakManagedAudioMix = NO;
        }
    }
}

- (void)evaluateAllPlayersForReason:(NSString *)reason {
    for (AVQueuePlayer *player in [_players allObjects]) {
        [self evaluatePlayer:player reason:reason];
    }
}

- (void)evaluatePlayer:(AVQueuePlayer *)player reason:(NSString *)reason {
    if (![self isMusicAudioPlayer:player]) {
        return;
    }

    AMCFPlayerState *pState = AMCFGetPlayerState(player);
    NSArray<AVPlayerItem *> *items = player.items;
    if (items.count == 0) {
        return;
    }

    if (!_settings.enabled) {
        [self clearManagedMixAndAdvanceForPlayer:player];
        _lastPlan = AMCFComputeTransitionPlan(nil, nil, nil, _settings);
        _lastDecisionSummary = @"已关闭";
        _lastMechanismSummary = @"已关闭";
        _lastScheduledAdvanceSeconds = 0.0;
        return;
    }

    if ([player respondsToSelector:@selector(supportsAdvanceTimeForOverlappedPlayback)] &&
        [player respondsToSelector:@selector(setSupportsAdvanceTimeForOverlappedPlayback:)] &&
        ![player supportsAdvanceTimeForOverlappedPlayback]) {
        @try {
            [player setSupportsAdvanceTimeForOverlappedPlayback:YES];
        } @catch (NSException *exception) {
            [self appendLog:[NSString stringWithFormat:@"late setSupportsOverlap ignored: %@", exception.reason] force:NO];
        }
    }

    AVPlayerItem *outgoing = items[0];
    AVPlayerItem *incoming = items.count > 1 ? items[1] : nil;

    [self applyAtmosPolicyBaseToPlayer:player outgoing:outgoing incoming:incoming];

    AMCFItemState *outgoingState = AMCFGetItemState(outgoing);
    if (pState.isOverlapping && outgoingState.introFadeDuration > 0.0 && !outgoingState.introFadeCleared) {
        double curSec = CMTimeGetSeconds(outgoing.currentTime);
        if (!isfinite(curSec) || curSec < outgoingState.introFadeDuration + 0.35) {
            return;
        }
    }

    double activeIntro = (outgoingState.introFadeDuration > 0.0 && !outgoingState.introFadeCleared)
        ? outgoingState.introFadeDuration
        : 0.0;

    AMCFTrackInfo *outInfo = [self buildTrackInfoForPlayerItem:outgoing];
    AMCFTrackInfo *inInfo = incoming ? [self buildTrackInfoForPlayerItem:incoming] : nil;
    [self prefetchLyricsIfNeededForPlayerItem:outgoing info:outInfo];
    if (incoming && inInfo) {
        [self prefetchLyricsIfNeededForPlayerItem:incoming info:inInfo];
    }
    AMCFPlaybackContext *ctx = [self currentPlaybackContextForPlayer:player];
    AMCFTransitionPlan *plan = AMCFComputeTransitionPlan(outInfo, inInfo, ctx, _settings);

    _lastOutgoingTitle = outInfo.title ?: @"未知曲目";
    _lastIncomingTitle = inInfo.title ?: @"队列末尾";
    _lastOutgoingDuration = outInfo.duration;
    _lastIncomingDuration = inInfo.duration;
    _lastOutgoingLyricEnd = outInfo.lastLyricEnd;
    _lastIncomingLyricStart = inInfo.firstLyricStart;
    _lastOutgoingSpatial = outInfo.isSpatialAudio;
    _lastOutgoingSpatialKnown = outInfo.spatialMetadataKnown;
    _lastIncomingSpatial = inInfo ? inInfo.isSpatialAudio : NO;
    _lastIncomingSpatialKnown = inInfo ? inInfo.spatialMetadataKnown : NO;
    _lastPlan = plan;

    BOOL nativeCanOverlap = (outgoing && incoming) &&
        [player respondsToSelector:@selector(canOverlapPlaybackFromPlayerItem:toPlayerItem:)] &&
        [player canOverlapPlaybackFromPlayerItem:outgoing toPlayerItem:incoming];

    if (_settings.atmosPolicy == AMCFAtmosPolicyOptimizeKeep &&
        plan.enabled && outgoing && incoming && outInfo.duration > plan.duration + 0.5) {
        double advanceSec = outInfo.duration - plan.duration;
        double curSec = CMTimeGetSeconds(outgoing.currentTime);
        if (isfinite(curSec) && curSec >= advanceSec - 8.0) {
            AMCFItemState *inState = AMCFGetItemState(incoming);
            if (!inState.tweakDisabledAtmosVariantSwitch &&
                [incoming respondsToSelector:@selector(setAutoSwitchAtmosStreamVariants:)]) {
                @try {
                    [incoming setAutoSwitchAtmosStreamVariants:NO];
                    inState.tweakDisabledAtmosVariantSwitch = YES;
                } @catch (NSException *exception) {
                }
            }
        }
    }

    if (outgoing && incoming) {
        NSString *pairKey = [NSString stringWithFormat:@"%p->%p", outgoing, incoming];
        if (![_lastLoggedPairKey isEqualToString:pairKey]) {
            _lastLoggedPairKey = pairKey;
            double pairSched = plan.enabled ? MAX(0.0, outInfo.duration - plan.duration) : 0.0;
            [self appendLog:[NSString stringWithFormat:@"PAIR out=«%@»(dur=%.1fs,stream=%d,fmt=%@,spatial=%@,buf=%.1fs) -> in=«%@»(dur=%.1fs,stream=%d,fmt=%@,spatial=%@,status=%ld,buf=%.1fs) | nativeCanOverlap=%d | atmos=%@ | plan=%.1fs@%.1fs | reason=%@ outLyricEnd=%.1fs inLyricStart=%.1fs",
                             _lastOutgoingTitle, outInfo.duration, AMCFIsItemStreaming(outgoing), AMCFAudioFormatTag(outgoing), AMCFSpatialTagForTrack(outInfo.spatialMetadataKnown, outInfo.isSpatialAudio), AMCFLoadedBufferDuration(outgoing),
                             _lastIncomingTitle, inInfo.duration, AMCFIsItemStreaming(incoming), AMCFAudioFormatTag(incoming), AMCFSpatialTagForTrack(inInfo.spatialMetadataKnown, inInfo.isSpatialAudio), (long)incoming.status, AMCFLoadedBufferDuration(incoming),
                             nativeCanOverlap,
                             AMCFStringForAtmosPolicy(_settings.atmosPolicy),
                             plan.enabled ? plan.duration : 0.0,
                             pairSched,
                             plan.reason ?: @"unknown",
                             outInfo.lastLyricEnd,
                             inInfo.firstLyricStart]
                      force:YES];
            [self scheduleStatusSnapshotFlushAfter:0.6];
        }
    }

    if (plan.enabled && outgoing && incoming && outInfo.duration > plan.duration + 0.5) {
        double curSec = CMTimeGetSeconds(outgoing.currentTime);

        if (nativeCanOverlap) {
            CMTime advanceTime = AMCFComputeAdvanceTimeForOverlappedPlayback(outInfo.duration, plan.duration);
            double advanceSec = CMTIME_IS_NUMERIC(advanceTime) ? CMTimeGetSeconds(advanceTime) : -1.0;

            if (advanceSec <= 0.5 || (!outgoingState.hasScheduledAdvance && isfinite(curSec) && curSec > 0.0 && curSec >= advanceSec - 0.5)) {
                _lastScheduledAdvanceSeconds = 0.0;
                _lastMechanismSummary = @"跳过";
                _lastDecisionSummary = @"跳过 (当前曲目已临近结尾)";
                [self applyAdvanceCMTime:kCMTimeInvalid toItem:outgoing];
                [self applyManagedForwardEndTime:kCMTimeInvalid toItem:outgoing];
                [self applyAudioMixToItem:outgoing
                            introDuration:activeIntro
                               outroStart:0.0
                            outroDuration:0.0
                            totalDuration:outInfo.duration
                               curveStyle:_settings.curveStyle];
                AMCFItemState *inState = AMCFGetItemState(incoming);
                inState.introFadeDuration = 0.0;
                inState.introFadeCleared = YES;
                [self applyAdvanceCMTime:kCMTimeInvalid toItem:incoming];
                [self applyAudioMixToItem:incoming
                            introDuration:0.0
                               outroStart:0.0
                            outroDuration:0.0
                            totalDuration:inInfo.duration
                               curveStyle:_settings.curveStyle];
            } else {
                _lastScheduledAdvanceSeconds = advanceSec;
                _lastMechanismSummary = @"CoreMedia 原生重叠";
                _lastDecisionSummary = [NSString stringWithFormat:@"%@ · %.2f 秒 @ %.1fs [原生重叠]",
                                        plan.isAutoMode ? @"自动" : @"手动",
                                        plan.duration,
                                        advanceSec];
                [self applyManagedForwardEndTime:kCMTimeInvalid toItem:outgoing];
                [self applyAdvanceCMTime:advanceTime toItem:outgoing];
                [self applyAudioMixToItem:outgoing
                            introDuration:activeIntro
                               outroStart:advanceSec
                            outroDuration:plan.duration
                            totalDuration:outInfo.duration
                               curveStyle:plan.curveStyle];

                AMCFItemState *inState = AMCFGetItemState(incoming);
                inState.introFadeDuration = plan.duration;
                inState.introFadeCleared = NO;
                [self applyAdvanceCMTime:kCMTimeInvalid toItem:incoming];
                [self applyAudioMixToItem:incoming
                            introDuration:plan.duration
                               outroStart:0.0
                            outroDuration:0.0
                            totalDuration:inInfo.duration > 0.0 ? inInfo.duration : (plan.duration + 30.0)
                               curveStyle:plan.curveStyle];

                pState.activeOutgoingItem = outgoing;
                pState.activeIncomingItem = incoming;

                if (isfinite(curSec) && curSec >= advanceSec + 0.45 && !pState.isOverlapping) {
                    pState.expectingEarlyAdvance = YES;
                    pState.earlyAdvanceArmedAt = CACurrentMediaTime();
                    pState.armedSwitchSeconds = curSec + 0.05;
                    [self applyManagedForwardEndTime:CMTimeMake(llround((curSec + 0.05) * 1000.0), 1000) toItem:outgoing];
                }
            }
        } else {
            double advanceSec = outInfo.duration - plan.duration;
            if (advanceSec <= 0.5 || (!outgoingState.hasScheduledAdvance && isfinite(curSec) && curSec > 0.0 && curSec >= advanceSec - 0.5)) {
                _lastScheduledAdvanceSeconds = 0.0;
                _lastMechanismSummary = @"跳过";
                _lastDecisionSummary = @"跳过 (当前曲目已临近结尾)";
                [self applyAdvanceCMTime:kCMTimeInvalid toItem:outgoing];
                [self applyManagedForwardEndTime:kCMTimeInvalid toItem:outgoing];
                [self applyAudioMixToItem:outgoing
                            introDuration:activeIntro
                               outroStart:0.0
                            outroDuration:0.0
                            totalDuration:outInfo.duration
                               curveStyle:_settings.curveStyle];
                AMCFItemState *inState = AMCFGetItemState(incoming);
                inState.introFadeDuration = 0.0;
                inState.introFadeCleared = YES;
                [self applyAdvanceCMTime:kCMTimeInvalid toItem:incoming];
                [self applyAudioMixToItem:incoming
                            introDuration:0.0
                               outroStart:0.0
                            outroDuration:0.0
                            totalDuration:inInfo.duration
                               curveStyle:_settings.curveStyle];
            } else {
                [self applyAdvanceCMTime:kCMTimeInvalid toItem:outgoing];
                outgoingState.hasScheduledAdvance = YES;
                outgoingState.scheduledAdvanceSeconds = advanceSec;
                _lastScheduledAdvanceSeconds = advanceSec;

                double prestartSec = MAX(0.0, advanceSec - 1.50);
                if (!_tailDRMBlocked && !outgoingState.tailPrewarmFailed &&
                    isfinite(curSec) && curSec >= MAX(1.5, advanceSec - 8.0) && curSec < advanceSec - 2.0 &&
                    !outgoingState.tailPrewarmAttempted) {
                    [self prewarmTailForItem:outgoing
                                   atSeconds:prestartSec
                                   fadeStart:advanceSec
                                fadeDuration:plan.duration
                                  curveStyle:plan.curveStyle
                                      player:player];
                }

                if (outgoingState.tailPrewarmReady && !_tailDRMBlocked) {
                    _lastMechanismSummary = outgoingState.tailPrestarted ? @"双轨静音预启中" : @"双轨预热已就绪";
                    _lastDecisionSummary = [NSString stringWithFormat:@"%@ · %.2f 秒 @ %.1fs [%@]",
                                            plan.isAutoMode ? @"自动" : @"手动",
                                            plan.duration,
                                            advanceSec,
                                            _lastMechanismSummary];

                    AMCFItemState *inState = AMCFGetItemState(incoming);
                    inState.introFadeDuration = plan.duration;
                    inState.introFadeCleared = NO;
                    [self applyAdvanceCMTime:kCMTimeInvalid toItem:incoming];
                    [self applyAudioMixToItem:incoming
                                introDuration:plan.duration
                                   outroStart:0.0
                                outroDuration:0.0
                                totalDuration:inInfo.duration > 0.0 ? inInfo.duration : (plan.duration + 30.0)
                                   curveStyle:plan.curveStyle];
                    [self applyManagedForwardEndTime:kCMTimeInvalid toItem:outgoing];

                    if (isfinite(curSec) && curSec >= prestartSec - 0.45 && curSec <= advanceSec - 0.20 &&
                        !outgoingState.tailPrestarted) {
                        [self silentPrestartTailForState:outgoingState outgoingItem:outgoing targetPrestartSeconds:prestartSec];
                    }
                    if (isfinite(curSec) && curSec >= advanceSec - 0.03 && curSec <= advanceSec + 0.5 &&
                        !_tailFadeArmed) {
                        [self beginTailFadeWithDuration:plan.duration curveStyle:plan.curveStyle player:player outgoing:outgoing incoming:incoming];
                        if (player.currentItem == outgoing && items.count >= 2) {
                            CFTimeInterval advT0 = CACurrentMediaTime();
                            float savedPlayerVol = player.volume;
                            if (savedPlayerVol <= 0.01f) {
                                savedPlayerVol = 1.0f;
                            }
                            pState.expectingEarlyAdvance = YES;
                            pState.earlyAdvanceArmedAt = advT0;
                            pState.armedSwitchSeconds = advanceSec;
                            player.volume = 0.0f;
                            if (_tailPlayer) {
                                _tailPlayer.volume = savedPlayerVol;
                            }
                            @try {
                                [player advanceToNextItem];
                            } @finally {
                                player.volume = savedPlayerVol;
                            }
                            double advMs = (CACurrentMediaTime() - advT0) * 1000.0;
                            AVPlayerItem *curItem = player.currentItem;
                            BOOL curIsIn = (curItem && curItem == incoming);
                            double inBuf = AMCFLoadedBufferDuration(incoming);
                            NSString *waitReason = player.reasonForWaitingToPlay ?: @"none";
                            [self appendLog:[NSString stringWithFormat:@"T_ADVANCE main_dt=%.1fms curIsIn=%d inCtrl=%ld inBuf=%.1fs wait=%@",
                                             advMs, curIsIn, (long)player.timeControlStatus, inBuf, waitReason]
                                      force:YES];
                            [self scheduleStatusSnapshotFlushAfter:1.0];
                        } else if (_tailPlayer) {
                            _tailPlayer.volume = 1.0f;
                        }
                    }
                    if (isfinite(curSec) && curSec >= advanceSec + 0.35 && player.currentItem == outgoing && items.count >= 2) {
                        pState.expectingEarlyAdvance = YES;
                        pState.earlyAdvanceArmedAt = CACurrentMediaTime();
                        [player advanceToNextItem];
                    }
                } else {
                    _lastMechanismSummary = _tailDRMBlocked ? @"双轨受限" : (outgoingState.tailPrewarmInFlight ? @"双轨预热中" : @"双轨待预热");
                    _lastDecisionSummary = [NSString stringWithFormat:@"%@ · %.2f 秒 @ %.1fs [%@]",
                                            plan.isAutoMode ? @"自动" : @"手动",
                                            plan.duration,
                                            advanceSec,
                                            _lastMechanismSummary];

                    AMCFItemState *inState = AMCFGetItemState(incoming);
                    inState.introFadeDuration = 0.0;
                    inState.introFadeCleared = YES;
                    [self applyAdvanceCMTime:kCMTimeInvalid toItem:incoming];
                    [self applyAudioMixToItem:incoming
                                introDuration:0.0
                                   outroStart:0.0
                                outroDuration:0.0
                                totalDuration:inInfo.duration
                                   curveStyle:_settings.curveStyle];
                    [self applyManagedForwardEndTime:kCMTimeInvalid toItem:outgoing];
                    [self applyAudioMixToItem:outgoing
                                introDuration:activeIntro
                                   outroStart:0.0
                                outroDuration:0.0
                                totalDuration:outInfo.duration
                                   curveStyle:_settings.curveStyle];
                }

                pState.activeOutgoingItem = outgoing;
                pState.activeIncomingItem = incoming;
            }
        }
    } else {
        _lastScheduledAdvanceSeconds = 0.0;
        _lastMechanismSummary = @"跳过";
        if ([plan.reason isEqualToString:@"atmos-stereo-mismatch"]) {
            _lastDecisionSummary = @"跳过 (杜比全景声跨制式直切)";
        } else {
            _lastDecisionSummary = [NSString stringWithFormat:@"跳过 (%@)", plan.reason ?: @"unavailable"];
        }
        [self applyAdvanceCMTime:kCMTimeInvalid toItem:outgoing];
        [self applyManagedForwardEndTime:kCMTimeInvalid toItem:outgoing];
        [self applyAudioMixToItem:outgoing
                    introDuration:activeIntro
                       outroStart:0.0
                    outroDuration:0.0
                    totalDuration:outInfo.duration
                       curveStyle:_settings.curveStyle];
        if (incoming) {
            [self applyAdvanceCMTime:kCMTimeInvalid toItem:incoming];
            [self applyManagedForwardEndTime:kCMTimeInvalid toItem:incoming];
            AMCFItemState *inState = AMCFGetItemState(incoming);
            inState.introFadeDuration = 0.0;
            inState.introFadeCleared = YES;
            [self applyAudioMixToItem:incoming
                        introDuration:0.0
                           outroStart:0.0
                        outroDuration:0.0
                        totalDuration:inInfo.duration
                           curveStyle:_settings.curveStyle];
        }
    }

    for (NSUInteger i = 2; i < items.count; i++) {
        AVPlayerItem *tail = items[i];
        [self applyAdvanceCMTime:kCMTimeInvalid toItem:tail];
        [self applyManagedForwardEndTime:kCMTimeInvalid toItem:tail];
        AMCFItemState *tailState = AMCFGetItemState(tail);
        if (tailState.tweakManagedAudioMix) {
            tailState.introFadeDuration = 0.0;
            tailState.introFadeCleared = YES;
            tailState.outroFadeDuration = 0.0;
            tailState.appliedSignature = nil;
            tail.audioMix = nil;
            tailState.tweakManagedAudioMix = NO;
        }
    }

    if (![reason isEqualToString:@"heartbeat"]) {
        [self appendLog:[NSString stringWithFormat:@"eval[%@] out=«%@»(%.1fs) in=«%@»(%.1fs) -> %@",
                         reason,
                         _lastOutgoingTitle,
                         _lastOutgoingDuration,
                         _lastIncomingTitle,
                         _lastIncomingDuration,
                         _lastDecisionSummary]
                  force:NO];
    }
}

- (void)handleManualAdvanceOnPlayer:(AVQueuePlayer *)player {
    if (![self isMusicAudioPlayer:player]) {
        return;
    }
    AMCFPlayerState *pState = AMCFGetPlayerState(player);
    if (pState.expectingEarlyAdvance && (CACurrentMediaTime() - pState.earlyAdvanceArmedAt) < 3.0) {
        pState.expectingEarlyAdvance = NO;
        pState.isOverlapping = YES;
        [self appendLog:@"early advance completed -> incoming fade-in active" force:YES];
        [self scheduleEvaluateForReason:@"early-advance"];
        return;
    }

    [self stopTailPlayerForReason:@"manual-skip"];
    pState.expectingEarlyAdvance = NO;
    pState.isOverlapping = NO;
    AVPlayerItem *cur = player.currentItem;
    if (cur) {
        [self applyManagedForwardEndTime:kCMTimeInvalid toItem:cur];
        AMCFItemState *state = AMCFGetItemState(cur);
        state.introFadeDuration = 0.0;
        state.introFadeCleared = YES;
        state.maxReachedTime = 0.0;
        state.appliedSignature = nil;
    }
    [self appendLog:@"manual advance: cleared intro fade on new current item" force:NO];
    [self evaluatePlayer:player reason:@"manual-advance"];
}

- (void)handleOverlappedWillBegin:(NSNotification *)note {
    AVPlayerItem *item = [note.object isKindOfClass:[AVPlayerItem class]] ? note.object : nil;
    for (AVQueuePlayer *player in [_players allObjects]) {
        if (![self isMusicAudioPlayer:player]) {
            continue;
        }
        AMCFPlayerState *pState = AMCFGetPlayerState(player);
        if (!item || item == pState.activeOutgoingItem || item == player.currentItem) {
            pState.isOverlapping = YES;
            [self appendLog:@"OverlappedPlaybackWillBegin" force:YES];
            break;
        }
    }
}

- (void)handleOverlappedDidComplete:(NSNotification *)note {
    for (AVQueuePlayer *player in [_players allObjects]) {
        if (![self isMusicAudioPlayer:player]) {
            continue;
        }
        AMCFPlayerState *pState = AMCFGetPlayerState(player);
        pState.isOverlapping = NO;
        AVPlayerItem *cur = player.currentItem;
        if (cur) {
            AMCFItemState *curState = AMCFGetItemState(cur);
            curState.introFadeDuration = 0.0;
            curState.introFadeCleared = YES;
        }
        [self appendLog:@"OverlappedPlaybackDidComplete: cleared intro fade" force:YES];
        [self evaluatePlayer:player reason:@"overlap-complete"];
        [self scheduleStatusSnapshotFlushAfter:0.6];
    }
}

- (void)handleTimeJumped:(NSNotification *)note {
    AVPlayerItem *item = [note.object isKindOfClass:[AVPlayerItem class]] ? note.object : nil;
    if (!item || item == _tailItem) {
        return;
    }
    for (AVQueuePlayer *player in [_players allObjects]) {
        if (![self isMusicAudioPlayer:player] || player.currentItem != item) {
            continue;
        }
        AMCFPlayerState *pState = AMCFGetPlayerState(player);
        AMCFItemState *itemState = AMCFGetItemState(item);
        double curSec = CMTimeGetSeconds(item.currentTime);

        if (!pState.expectingEarlyAdvance) {
            itemState.hasScheduledAdvance = NO;
            itemState.tailPrewarmAttempted = NO;
            itemState.tailPrewarmInFlight = NO;
            itemState.tailPrewarmReady = NO;
            itemState.tailPrestarted = NO;
            itemState.tailPrewarmFailed = NO;
            [self applyManagedForwardEndTime:kCMTimeInvalid toItem:item];
            if ((_tailPlaybackActive || _tailPrestartStarted || _tailItem != nil) && curSec > 2.0) {
                [self stopTailPlayerForReason:@"user-seek"];
            }
        }

        if (itemState.introFadeDuration > 0.0 && !itemState.introFadeCleared) {
            if (!pState.isOverlapping || itemState.maxReachedTime > 1.5 || curSec > 1.5) {
                itemState.introFadeDuration = 0.0;
                itemState.introFadeCleared = YES;
                pState.isOverlapping = NO;
                [self appendLog:[NSString stringWithFormat:@"timeJumped at %.2fs: cleared intro fade", curSec] force:NO];
            }
        }
        [self evaluatePlayer:player reason:@"time-jumped"];
    }
}

- (void)handleItemDidPlayToEnd:(NSNotification *)note {
    AVPlayerItem *endedItem = [note.object isKindOfClass:[AVPlayerItem class]] ? note.object : nil;
    if (endedItem && endedItem == _tailItem) {
        [self stopTailPlayerForReason:@"tail-ended"];
        return;
    }
    if (endedItem) {
        CFTimeInterval endT0 = CACurrentMediaTime();
        [self applyManagedForwardEndTime:kCMTimeInvalid toItem:endedItem];
        for (AVQueuePlayer *player in [_players allObjects]) {
            if (![self isMusicAudioPlayer:player]) {
                continue;
            }
            AMCFPlayerState *pState = AMCFGetPlayerState(player);
            if (endedItem == pState.activeOutgoingItem) {
                BOOL wasExpecting = pState.expectingEarlyAdvance;
                if (wasExpecting) {
                    pState.expectingEarlyAdvance = NO;
                    pState.isOverlapping = YES;
                }
                AVPlayerItem *curItem = player.currentItem;
                BOOL curIsIn = (curItem && curItem == pState.activeIncomingItem);
                double inCur = curItem ? CMTimeGetSeconds(curItem.currentTime) : -1.0;
                double inBuf = AMCFLoadedBufferDuration(curItem);
                NSString *waitReason = player.reasonForWaitingToPlay ?: @"none";
                double mainMs = (CACurrentMediaTime() - endT0) * 1000.0;
                [self appendLog:[NSString stringWithFormat:@"T_DID_END main_dt=%.1fms expect=%d curIsIn=%d inCur=%.2fs inCtrl=%ld inBuf=%.1fs wait=%@",
                                 mainMs, wasExpecting, curIsIn, isfinite(inCur) ? inCur : -1.0, (long)player.timeControlStatus, inBuf, waitReason]
                          force:YES];
                [self scheduleStatusSnapshotFlushAfter:1.0];
            }
        }
    }
    [self scheduleEvaluateForReason:@"item-ended"];
}

- (void)writeStatusSnapshotNow {
    AMCFSettingsState *cfg = _settings ?: AMCFLoadSettingsState();
    AVQueuePlayer *musicPlayer = [self primaryMusicPlayer];
    BOOL supportsOverlap = NO;
    if (musicPlayer && [musicPlayer respondsToSelector:@selector(supportsAdvanceTimeForOverlappedPlayback)]) {
        supportsOverlap = [musicPlayer supportsAdvanceTimeForOverlappedPlayback];
    }

    [_cacheLock lock];
    NSArray<NSString *> *logsCopy = [_logRing copy];
    [_cacheLock unlock];

    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"AMCrossfade %@ (%@)\n", AMCFModuleVersion, AMCFModuleBuildTimestamp()];
    [out appendFormat:@"seq=%.3f\n", [[NSDate date] timeIntervalSince1970]];
    [out appendFormat:@"state=%@ | mode=%@ | curve=%@ | atmos=%@\n",
     cfg.enabled ? @"已启用" : @"已关闭",
     cfg.mode == AMCFCrossfadeModeAuto ? @"自动" : @"手动",
     AMCFDisplayNameForCurveStyle(cfg.curveStyle),
     AMCFDisplayNameForAtmosPolicy(cfg.atmosPolicy)];
    [out appendFormat:@"player=%p nativeOverlapAPI=%@ tailDRMBlocked=%@ queueItems=%lu\n",
     musicPlayer,
     supportsOverlap ? @"YES" : @"NO(iOS16)",
     _tailDRMBlocked ? @"YES" : @"NO",
     (unsigned long)musicPlayer.items.count];
    [out appendFormat:@"decision=%@\n", _lastDecisionSummary ?: @"等待切歌评估"];
    [out appendFormat:@"outgoing=«%@» (dur=%.1fs, spatial=%@, lyricEnd=%.1fs, advanceAt=%.1fs)\n",
     _lastOutgoingTitle ?: @"-", _lastOutgoingDuration, AMCFSpatialTagForTrack(_lastOutgoingSpatialKnown, _lastOutgoingSpatial), _lastOutgoingLyricEnd, _lastScheduledAdvanceSeconds];
    [out appendFormat:@"incoming=«%@» (dur=%.1fs, spatial=%@, lyricStart=%.1fs)\n",
     _lastIncomingTitle ?: @"-", _lastIncomingDuration, AMCFSpatialTagForTrack(_lastIncomingSpatialKnown, _lastIncomingSpatial), _lastIncomingLyricStart];

    if (logsCopy.count > 0) {
        [out appendString:@"\n--- Recent Events ---\n"];
        [out appendString:[logsCopy componentsJoinedByString:@"\n"]];
    }

    AMCFWriteStatusSnapshot(out);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)AMCFStatusUpdatedNotification,
                                         NULL, NULL, YES);
}

@end

// MARK: - Darwin Callbacks

static void AMCFDarwinPrefsChangedCallback(CFNotificationCenterRef center,
                                           void *observer,
                                           CFStringRef name,
                                           const void *object,
                                           CFDictionaryRef userInfo) {
    [[AMCFCoordinator shared] reloadSettings];
}

static void AMCFDarwinRequestStatusCallback(CFNotificationCenterRef center,
                                            void *observer,
                                            CFStringRef name,
                                            const void *object,
                                            CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[AMCFCoordinator shared] evaluateAllPlayersForReason:@"status-request"];
        [[AMCFCoordinator shared] writeStatusSnapshotNow];
    });
}

static void AMCFDarwinClearLogsCallback(CFNotificationCenterRef center,
                                        void *observer,
                                        CFStringRef name,
                                        const void *object,
                                        CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[AMCFCoordinator shared] clearLogsAndSnapshot];
    });
}

// MARK: - Hooks

static void AMCFEnableOverlappedSupportOnInit(AVQueuePlayer *player) {
    if (![player isKindOfClass:[AVQueuePlayer class]]) {
        return;
    }
    if ([player respondsToSelector:@selector(setSupportsAdvanceTimeForOverlappedPlayback:)]) {
        @try {
            if (![player respondsToSelector:@selector(supportsAdvanceTimeForOverlappedPlayback)] ||
                ![player supportsAdvanceTimeForOverlappedPlayback]) {
                [player setSupportsAdvanceTimeForOverlappedPlayback:YES];
            }
        } @catch (NSException *exception) {
        }
    }
    [[AMCFCoordinator shared] registerQueuePlayer:player];
}

%hook AVQueuePlayer

- (instancetype)init {
    AVQueuePlayer *player = %orig;
    AMCFEnableOverlappedSupportOnInit(player);
    return player;
}

- (instancetype)initWithItems:(NSArray<AVPlayerItem *> *)items {
    AVQueuePlayer *player = %orig;
    AMCFEnableOverlappedSupportOnInit(player);
    [[AMCFCoordinator shared] scheduleEvaluateForReason:@"initWithItems"];
    return player;
}

- (void)insertItem:(AVPlayerItem *)item afterItem:(AVPlayerItem *)afterItem {
    %orig;
    [[AMCFCoordinator shared] scheduleEvaluateForReason:@"insertItem"];
}

- (void)removeItem:(AVPlayerItem *)item {
    %orig;
    [[AMCFCoordinator shared] scheduleEvaluateForReason:@"removeItem"];
}

- (void)removeAllItems {
    %orig;
    [[AMCFCoordinator shared] scheduleEvaluateForReason:@"removeAllItems"];
}

- (void)advanceToNextItem {
    AMCFPlayerState *pState = AMCFGetPlayerState(self);
    pState.manualAdvanceDepth++;
    %orig;
    pState.manualAdvanceDepth = MAX(0, pState.manualAdvanceDepth - 1);
    [[AMCFCoordinator shared] handleManualAdvanceOnPlayer:self];
}

%end

%hook AVPlayer

- (instancetype)initWithPlayerItem:(AVPlayerItem *)item {
    AVPlayer *player = %orig;
    if ([player isKindOfClass:[AVQueuePlayer class]]) {
        AMCFEnableOverlappedSupportOnInit((AVQueuePlayer *)player);
    }
    return player;
}

- (void)replaceCurrentItemWithPlayerItem:(AVPlayerItem *)item {
    if ([self isKindOfClass:[AVQueuePlayer class]]) {
        AVQueuePlayer *qp = (AVQueuePlayer *)self;
        AMCFPlayerState *pState = AMCFGetPlayerState(qp);
        pState.manualAdvanceDepth++;
        %orig;
        pState.manualAdvanceDepth = MAX(0, pState.manualAdvanceDepth - 1);
        [[AMCFCoordinator shared] handleManualAdvanceOnPlayer:qp];
        return;
    }
    %orig;
}

%end

// MARK: - Dynamic Private Method Hooks

typedef id (*AMCFInitDispatchQueueIMP)(__attribute__((ns_consumed)) id, SEL, dispatch_queue_t) __attribute__((ns_returns_retained));
static AMCFInitDispatchQueueIMP AMCFOrigPlayerInitWithDispatchQueue = NULL;
static id AMCFHookPlayerInitWithDispatchQueue(__attribute__((ns_consumed)) id self,
                                              SEL _cmd,
                                              dispatch_queue_t queue) __attribute__((ns_returns_retained)) {
    id player = AMCFOrigPlayerInitWithDispatchQueue
        ? AMCFOrigPlayerInitWithDispatchQueue(self, _cmd, queue)
        : nil;
    if ([player isKindOfClass:[AVQueuePlayer class]]) {
        AMCFEnableOverlappedSupportOnInit((AVQueuePlayer *)player);
    }
    return player;
}

static void (*AMCFOrigQueuePlayerSetSupportsOverlap)(id, SEL, BOOL) = NULL;
static void AMCFHookQueuePlayerSetSupportsOverlap(id self, SEL _cmd, BOOL supports) {
    if ([self respondsToSelector:@selector(supportsAdvanceTimeForOverlappedPlayback)] &&
        [(AVQueuePlayer *)self supportsAdvanceTimeForOverlappedPlayback]) {
        return;
    }
    if (AMCFOrigQueuePlayerSetSupportsOverlap) {
        @try {
            AMCFOrigQueuePlayerSetSupportsOverlap(self, _cmd, YES);
        } @catch (NSException *exception) {
        }
    }
}

static void (*AMCFOrigQueuePlayerMPCSetSupportsOverlap)(id, SEL, BOOL) = NULL;
static void AMCFHookQueuePlayerMPCSetSupportsOverlap(id self, SEL _cmd, BOOL supports) {
    AMCFEnableOverlappedSupportOnInit((AVQueuePlayer *)self);
}

static void (*AMCFOrigMPAVItemSetPlayerItem)(id, SEL, AVPlayerItem *) = NULL;
static void AMCFHookMPAVItemSetPlayerItem(id self, SEL _cmd, AVPlayerItem *item) {
    if (AMCFOrigMPAVItemSetPlayerItem) {
        AMCFOrigMPAVItemSetPlayerItem(self, _cmd, item);
    }
    [[AMCFCoordinator shared] linkMPAVItem:self toPlayerItem:item];
}

static void (*AMCFOrigMPAVItemReplacePlayerItem)(id, SEL, AVPlayerItem *) = NULL;
static void AMCFHookMPAVItemReplacePlayerItem(id self, SEL _cmd, AVPlayerItem *item) {
    if (AMCFOrigMPAVItemReplacePlayerItem) {
        AMCFOrigMPAVItemReplacePlayerItem(self, _cmd, item);
    }
    [[AMCFCoordinator shared] linkMPAVItem:self toPlayerItem:item];
}

static void (*AMCFOrigMPAVItemAddObservations)(id, SEL, AVPlayerItem *) = NULL;
static void AMCFHookMPAVItemAddObservations(id self, SEL _cmd, AVPlayerItem *item) {
    if (AMCFOrigMPAVItemAddObservations) {
        AMCFOrigMPAVItemAddObservations(self, _cmd, item);
    }
    [[AMCFCoordinator shared] linkMPAVItem:self toPlayerItem:item];
}

static void (*AMCFOrigMPModelLyricsSetTTML)(id, SEL, NSString *) = NULL;
static void AMCFHookMPModelLyricsSetTTML(id self, SEL _cmd, NSString *ttml) {
    if (AMCFOrigMPModelLyricsSetTTML) {
        AMCFOrigMPModelLyricsSetTTML(self, _cmd, ttml);
    }
    [[AMCFCoordinator shared] recordTTML:ttml];
}

static void AMCFInstallHookIfPresent(Class cls, SEL sel, IMP replacement, IMP *origOut) {
    if (!cls || !sel || !replacement) {
        return;
    }
    if (class_getInstanceMethod(cls, sel) != NULL) {
        MSHookMessageEx(cls, sel, replacement, origOut);
    }
}

%ctor {
    @autoreleasepool {
        %init;

        Class qpClass = [AVQueuePlayer class];
        AMCFInstallHookIfPresent([AVPlayer class],
                                 @selector(initWithDispatchQueue:),
                                 (IMP)AMCFHookPlayerInitWithDispatchQueue,
                                 (IMP *)&AMCFOrigPlayerInitWithDispatchQueue);
        AMCFInstallHookIfPresent(qpClass,
                                 @selector(setSupportsAdvanceTimeForOverlappedPlayback:),
                                 (IMP)AMCFHookQueuePlayerSetSupportsOverlap,
                                 (IMP *)&AMCFOrigQueuePlayerSetSupportsOverlap);
        AMCFInstallHookIfPresent(qpClass,
                                 @selector(mpc_setSupportsAdvanceTimeForOverlappedPlayback:),
                                 (IMP)AMCFHookQueuePlayerMPCSetSupportsOverlap,
                                 (IMP *)&AMCFOrigQueuePlayerMPCSetSupportsOverlap);

        Class mpAVItemClass = NSClassFromString(@"MPAVItem");
        AMCFInstallHookIfPresent(mpAVItemClass,
                                 @selector(setPlayerItem:),
                                 (IMP)AMCFHookMPAVItemSetPlayerItem,
                                 (IMP *)&AMCFOrigMPAVItemSetPlayerItem);
        AMCFInstallHookIfPresent(mpAVItemClass,
                                 @selector(replacePlayerItemWithPlayerItem:),
                                 (IMP)AMCFHookMPAVItemReplacePlayerItem,
                                 (IMP *)&AMCFOrigMPAVItemReplacePlayerItem);
        AMCFInstallHookIfPresent(mpAVItemClass,
                                 @selector(_addObservationsForAVPlayerItem:),
                                 (IMP)AMCFHookMPAVItemAddObservations,
                                 (IMP *)&AMCFOrigMPAVItemAddObservations);

        Class mpModelLyricsClass = NSClassFromString(@"MPModelLyrics");
        AMCFInstallHookIfPresent(mpModelLyricsClass,
                                 @selector(setTTML:),
                                 (IMP)AMCFHookMPModelLyricsSetTTML,
                                 (IMP *)&AMCFOrigMPModelLyricsSetTTML);

        CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(darwin,
                                        NULL,
                                        AMCFDarwinPrefsChangedCallback,
                                        (__bridge CFStringRef)AMCFPrefsChangedNotification,
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin,
                                        NULL,
                                        AMCFDarwinRequestStatusCallback,
                                        (__bridge CFStringRef)AMCFRequestStatusNotification,
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin,
                                        NULL,
                                        AMCFDarwinClearLogsCallback,
                                        (__bridge CFStringRef)AMCFRequestClearLogsNotification,
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);

        [AMCFCoordinator shared];
    }
}
