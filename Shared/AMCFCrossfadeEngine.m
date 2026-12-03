#import "AMCFCrossfadeEngine.h"

#include <math.h>

@implementation AMCFTrackInfo

- (instancetype)init {
    self = [super init];
    if (self) {
        _firstLyricStart = -1.0;
        _lastLyricEnd = -1.0;
    }
    return self;
}

@end

@implementation AMCFSettingsState

- (instancetype)init {
    self = [super init];
    if (self) {
        _enabled = YES;
        _mode = AMCFCrossfadeModeAuto;
        _manualSeconds = 6.0;
        _autoMaxSeconds = 8.0;
        _autoDefaultSeconds = 5.0;
        _curveStyle = AMCFCurveStyleEqualPower;
        _atmosPolicy = AMCFAtmosPolicySkipMismatch;
        _skipSameAlbumSequential = YES;
        _debugLogging = NO;
    }
    return self;
}

@end

@implementation AMCFPlaybackContext
@end

@implementation AMCFTransitionPlan

- (instancetype)init {
    self = [super init];
    if (self) {
        _reason = @"";
    }
    return self;
}

@end

double AMCFClampDouble(double value, double minValue, double maxValue) {
    if (isnan(value)) {
        return minValue;
    }
    if (value < minValue) {
        return minValue;
    }
    if (value > maxValue) {
        return maxValue;
    }
    return value;
}

static double AMCFSigmoidRaw(double u) {
    return 1.0 / (1.0 + exp(-8.0 * (u - 0.5)));
}

double AMCFVolumeForFadeIn(AMCFCurveStyle style, double progress) {
    double p = AMCFClampDouble(progress, 0.0, 1.0);
    if (p <= 0.0) {
        return 0.0;
    }
    if (p >= 1.0) {
        return 1.0;
    }

    switch (style) {
        case AMCFCurveStyleEqualPower:
            return AMCFClampDouble(sin(p * M_PI_2), 0.0, 1.0);
        case AMCFCurveStyleLogExp: {
            const double c = 10.0;
            return AMCFClampDouble(log(1.0 + (c - 1.0) * p) / log(c), 0.0, 1.0);
        }
        case AMCFCurveStyleSCurve: {
            const double s0 = AMCFSigmoidRaw(0.0);
            const double s1 = AMCFSigmoidRaw(1.0);
            return AMCFClampDouble((AMCFSigmoidRaw(p) - s0) / (s1 - s0), 0.0, 1.0);
        }
        case AMCFCurveStyleLinear:
            return p;
    }
    return p;
}

double AMCFVolumeForFadeOut(AMCFCurveStyle style, double progress) {
    double p = AMCFClampDouble(progress, 0.0, 1.0);
    if (p <= 0.0) {
        return 1.0;
    }
    if (p >= 1.0) {
        return 0.0;
    }

    switch (style) {
        case AMCFCurveStyleEqualPower:
            return AMCFClampDouble(cos(p * M_PI_2), 0.0, 1.0);
        case AMCFCurveStyleLogExp: {
            const double c = 10.0;
            return AMCFClampDouble((pow(c, 1.0 - p) - 1.0) / (c - 1.0), 0.0, 1.0);
        }
        case AMCFCurveStyleSCurve:
            return AMCFClampDouble(1.0 - AMCFVolumeForFadeIn(AMCFCurveStyleSCurve, p), 0.0, 1.0);
        case AMCFCurveStyleLinear:
            return 1.0 - p;
    }
    return 1.0 - p;
}

void AMCFGenerateRampSegments(AMCFCurveStyle style,
                              BOOL isFadeIn,
                              NSUInteger segmentCount,
                              AMCFRampSegment *outSegments) {
    if (segmentCount == 0 || outSegments == NULL) {
        return;
    }

    for (NSUInteger i = 0; i < segmentCount; i++) {
        double t0 = (double)i / (double)segmentCount;
        double t1 = (double)(i + 1) / (double)segmentCount;
        double v0 = isFadeIn ? AMCFVolumeForFadeIn(style, t0) : AMCFVolumeForFadeOut(style, t0);
        double v1 = isFadeIn ? AMCFVolumeForFadeIn(style, t1) : AMCFVolumeForFadeOut(style, t1);
        if (i == 0) {
            v0 = isFadeIn ? 0.0 : 1.0;
        }
        if (i == segmentCount - 1) {
            v1 = isFadeIn ? 1.0 : 0.0;
            t1 = 1.0;
        }
        outSegments[i].startVolume = (float)v0;
        outSegments[i].endVolume = (float)v1;
        outSegments[i].normalizedStart = t0;
        outSegments[i].normalizedDuration = t1 - t0;
    }
}

static NSString *AMCFNormalizedText(NSString * _Nullable text) {
    if (![text isKindOfClass:[NSString class]]) {
        return @"";
    }
    return [[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
}

BOOL AMCFShouldTreatAsSameAlbumSequential(AMCFTrackInfo * _Nullable outgoing,
                                          AMCFTrackInfo * _Nullable incoming) {
    if (!outgoing || !incoming) {
        return NO;
    }

    if (outgoing.trackNumber <= 0 || incoming.trackNumber != outgoing.trackNumber + 1) {
        return NO;
    }

    if (outgoing.discNumber > 0 && incoming.discNumber > 0) {
        if (outgoing.discNumber != incoming.discNumber) {
            return NO;
        }
    } else if (outgoing.discNumber > 1 || incoming.discNumber > 1) {
        return NO;
    }

    NSString *outAlbumID = AMCFNormalizedText(outgoing.albumID);
    NSString *inAlbumID = AMCFNormalizedText(incoming.albumID);
    if (outAlbumID.length > 0 && inAlbumID.length > 0) {
        return [outAlbumID isEqualToString:inAlbumID];
    }

    NSString *outAlbum = AMCFNormalizedText(outgoing.albumTitle);
    NSString *inAlbum = AMCFNormalizedText(incoming.albumTitle);
    if (outAlbum.length == 0 || inAlbum.length == 0 || ![outAlbum isEqualToString:inAlbum]) {
        return NO;
    }

    NSString *outArtist = AMCFNormalizedText(outgoing.artist);
    NSString *inArtist = AMCFNormalizedText(incoming.artist);
    if (outArtist.length > 0 && inArtist.length > 0) {
        return [outArtist isEqualToString:inArtist];
    }
    return YES;
}

static AMCFTransitionPlan *AMCFDisabledPlan(AMCFSettingsState *settings, NSString *reason) {
    AMCFTransitionPlan *plan = [[AMCFTransitionPlan alloc] init];
    plan.enabled = NO;
    plan.duration = 0.0;
    plan.curveStyle = settings.curveStyle;
    plan.isAutoMode = (settings.mode == AMCFCrossfadeModeAuto);
    plan.reason = reason;
    return plan;
}

AMCFTransitionPlan *AMCFComputeTransitionPlan(AMCFTrackInfo * _Nullable outgoing,
                                              AMCFTrackInfo * _Nullable incoming,
                                              AMCFPlaybackContext * _Nullable context,
                                              AMCFSettingsState *settings) {
    AMCFSettingsState *cfg = settings ?: [[AMCFSettingsState alloc] init];
    if (!cfg.enabled) {
        return AMCFDisabledPlan(cfg, @"disabled");
    }
    if (context.isRepeatOne) {
        return AMCFDisabledPlan(cfg, @"repeat-one");
    }
    if (context.isExternalPlayback) {
        return AMCFDisabledPlan(cfg, @"external-playback");
    }
    if (!outgoing) {
        return AMCFDisabledPlan(cfg, @"missing-outgoing");
    }
    if (!incoming) {
        return AMCFDisabledPlan(cfg, @"no-incoming-item");
    }

    if ((outgoing.duration > 0.0 && outgoing.duration < 15.0) ||
        (incoming.duration > 0.0 && incoming.duration < 12.0)) {
        return AMCFDisabledPlan(cfg, @"track-too-short");
    }

    if (cfg.skipSameAlbumSequential && !context.isShuffle &&
        AMCFShouldTreatAsSameAlbumSequential(outgoing, incoming)) {
        return AMCFDisabledPlan(cfg, @"same-album-sequential");
    }

    if (cfg.atmosPolicy == AMCFAtmosPolicySkipMismatch &&
        outgoing.spatialMetadataKnown && incoming.spatialMetadataKnown &&
        outgoing.isSpatialAudio != incoming.isSpatialAudio) {
        return AMCFDisabledPlan(cfg, @"atmos-stereo-mismatch");
    }

    double maxAllowed = 60.0;
    if (outgoing.duration > 0.0) {
        maxAllowed = fmin(maxAllowed, outgoing.duration * 0.45);
    }
    if (incoming.duration > 0.0) {
        maxAllowed = fmin(maxAllowed, incoming.duration * 0.45);
    }

    if (cfg.mode == AMCFCrossfadeModeManual) {
        double dur = AMCFClampDouble(cfg.manualSeconds, 1.0, 60.0);
        dur = fmin(dur, maxAllowed);
        if (dur < 1.0) {
            return AMCFDisabledPlan(cfg, @"track-too-short");
        }
        AMCFTransitionPlan *plan = [[AMCFTransitionPlan alloc] init];
        plan.enabled = YES;
        plan.duration = round(dur * 100.0) / 100.0;
        plan.curveStyle = cfg.curveStyle;
        plan.isAutoMode = NO;
        plan.reason = @"manual";
        return plan;
    }

    double autoCap = AMCFClampDouble(cfg.autoMaxSeconds, 3.0, 60.0);
    double autoDefault = AMCFClampDouble(cfg.autoDefaultSeconds, 1.0, 60.0);
    double dur = autoDefault;
    NSString *reason = @"auto-default-fallback";

    if (outgoing.lastLyricEnd > 0.0 && outgoing.duration > outgoing.lastLyricEnd) {
        double outroTail = outgoing.duration - outgoing.lastLyricEnd;
        if (outroTail < 1.8) {
            dur = AMCFClampDouble(1.5 + outroTail * 0.4, 1.5, 2.2);
            reason = @"auto-tight-outro";
        } else if (outroTail <= 8.0) {
            dur = outroTail * 0.85;
            reason = @"auto-outro-match";
        } else {
            dur = 6.8 + (outroTail - 8.0) * 0.35;
            reason = @"auto-long-outro";
        }

        if (incoming.firstLyricStart >= 0.0) {
            if (incoming.firstLyricStart < 1.5) {
                double vocalSafe = fmax(2.0, outroTail * 0.7);
                if (dur > vocalSafe) {
                    dur = vocalSafe;
                    reason = @"auto-vocal-protect";
                }
            } else if (incoming.firstLyricStart >= 4.0 && outroTail >= 4.0) {
                double bridge = fmin(outroTail, incoming.firstLyricStart) * 0.9;
                if (bridge > dur) {
                    dur = bridge;
                    reason = @"auto-intro-outro-bridge";
                }
            }
        }
    } else if (outgoing.duration > 0.0) {
        if (outgoing.duration < 90.0) {
            dur = fmin(autoDefault, 3.0);
            reason = @"auto-short-duration-fallback";
        } else if (outgoing.duration > 240.0) {
            dur = autoDefault + 1.5;
            reason = @"auto-long-duration-fallback";
        }
    }

    dur = fmin(dur, autoCap);
    dur = fmin(dur, maxAllowed);
    if (dur < 1.0) {
        return AMCFDisabledPlan(cfg, @"track-too-short");
    }

    dur = AMCFClampDouble(round(dur * 100.0) / 100.0, 1.0, 60.0);

    AMCFTransitionPlan *plan = [[AMCFTransitionPlan alloc] init];
    plan.enabled = YES;
    plan.duration = dur;
    plan.curveStyle = cfg.curveStyle;
    plan.isAutoMode = YES;
    plan.reason = reason;
    return plan;
}

CMTime AMCFComputeAdvanceTimeForOverlappedPlayback(double outgoingDuration,
                                                   double crossfadeDuration) {
    if (!isfinite(outgoingDuration) || !isfinite(crossfadeDuration) ||
        crossfadeDuration <= 0.0 || outgoingDuration <= crossfadeDuration + 0.5) {
        return kCMTimeInvalid;
    }
    double advanceSeconds = outgoingDuration - crossfadeDuration;
    return CMTimeMake(llround(advanceSeconds * 1000.0), 1000);
}

static double AMCFParseTTMLTimestamp(NSString *raw) {
    NSString *s = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (s.length == 0) {
        return -1.0;
    }
    if ([s hasSuffix:@"ms"]) {
        double ms = [[s substringToIndex:s.length - 2] doubleValue];
        return ms >= 0.0 ? (ms / 1000.0) : -1.0;
    }
    if ([s hasSuffix:@"s"]) {
        double sec = [[s substringToIndex:s.length - 1] doubleValue];
        return sec >= 0.0 ? sec : -1.0;
    }

    NSArray<NSString *> *parts = [s componentsSeparatedByString:@":"];
    if (parts.count == 1) {
        double sec = [parts[0] doubleValue];
        return sec >= 0.0 ? sec : -1.0;
    }
    if (parts.count == 2) {
        double min = [parts[0] doubleValue];
        double sec = [parts[1] doubleValue];
        return (min >= 0.0 && sec >= 0.0) ? (min * 60.0 + sec) : -1.0;
    }
    if (parts.count == 3) {
        double hr = [parts[0] doubleValue];
        double min = [parts[1] doubleValue];
        double sec = [parts[2] doubleValue];
        return (hr >= 0.0 && min >= 0.0 && sec >= 0.0) ? (hr * 3600.0 + min * 60.0 + sec) : -1.0;
    }
    return -1.0;
}

static NSString * _Nullable AMCFExtractAttr(NSString *tagText, NSRegularExpression *regex) {
    NSTextCheckingResult *match = [regex firstMatchInString:tagText options:0 range:NSMakeRange(0, tagText.length)];
    if (!match || match.numberOfRanges < 2) {
        return nil;
    }
    NSRange r = [match rangeAtIndex:1];
    return r.location != NSNotFound ? [tagText substringWithRange:r] : nil;
}

static BOOL AMCFIsNonVocalCreditOrMarker(NSString *plainText) {
    if (plainText.length == 0) {
        return YES;
    }
    static NSRegularExpression *zhCreditRegex;
    static NSRegularExpression *enCreditRegex;
    static NSRegularExpression *markerRegex;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        zhCreditRegex = [NSRegularExpression regularExpressionWithPattern:
                         @"^(创作者|词曲|作词|作曲|作詞|编曲|編曲|制作人|制作|混音|母带|录音|监制|出品|发行|演唱|原唱|词|曲)\\s*[:：]"
                                                               options:0
                                                                 error:NULL];
        enCreditRegex = [NSRegularExpression regularExpressionWithPattern:
                         @"^(written by|lyrics by|music by|composed by|arranged by|produced by|songwriters?)\\b(\\s*[:：]|\\s+)"
                                                               options:NSRegularExpressionCaseInsensitive
                                                                 error:NULL];
        markerRegex = [NSRegularExpression regularExpressionWithPattern:
                       @"^[\\[\\(（【]?\\s*(instrumental|纯音乐|纯音乐，请欣赏|间奏|尾奏|前奏)\\s*[\\]\\)）】]?$"
                                                             options:NSRegularExpressionCaseInsensitive
                                                               error:NULL];
    });

    NSRange fullRange = NSMakeRange(0, plainText.length);
    if ([zhCreditRegex firstMatchInString:plainText options:0 range:fullRange] != nil) {
        return YES;
    }
    if ([enCreditRegex firstMatchInString:plainText options:0 range:fullRange] != nil) {
        return YES;
    }
    if ([markerRegex firstMatchInString:plainText options:0 range:fullRange] != nil) {
        return YES;
    }
    return NO;
}

static BOOL AMCFParseTTMLInternal(NSString * _Nullable ttml,
                                  double * _Nullable outFirstLyricStart,
                                  double * _Nullable outLastLyricEnd,
                                  NSString * _Nullable * _Nullable outTailDiagnostics) {
    if (ttml.length == 0) {
        if (outTailDiagnostics) {
            *outTailDiagnostics = @"empty";
        }
        return NO;
    }

    static NSRegularExpression *pTagRegex;
    static NSRegularExpression *beginRegex;
    static NSRegularExpression *endRegex;
    static NSRegularExpression *tagStripRegex;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        pTagRegex = [NSRegularExpression regularExpressionWithPattern:@"<p\\b((?:[^>/]|/(?!>))*)>(.*?)</p>"
                                                              options:(NSRegularExpressionCaseInsensitive |
                                                                       NSRegularExpressionDotMatchesLineSeparators)
                                                                error:NULL];
        beginRegex = [NSRegularExpression regularExpressionWithPattern:@"\\bbegin\\s*=\\s*[\"']([^\"']+)[\"']"
                                                               options:NSRegularExpressionCaseInsensitive
                                                                 error:NULL];
        endRegex = [NSRegularExpression regularExpressionWithPattern:@"\\bend\\s*=\\s*[\"']([^\"']+)[\"']"
                                                             options:NSRegularExpressionCaseInsensitive
                                                               error:NULL];
        tagStripRegex = [NSRegularExpression regularExpressionWithPattern:@"<[^>]+>"
                                                                  options:0
                                                                    error:NULL];
    });

    __block BOOL found = NO;
    __block double minBegin = INFINITY;
    __block double maxEnd = -1.0;
    __block NSUInteger totalP = 0;
    __block NSUInteger skippedCount = 0;
    NSMutableArray<NSString *> *tailWindow = outTailDiagnostics ? [NSMutableArray arrayWithCapacity:4] : nil;

    [pTagRegex enumerateMatchesInString:ttml
                                options:0
                                  range:NSMakeRange(0, ttml.length)
                             usingBlock:^(NSTextCheckingResult *result, NSMatchingFlags flags, BOOL *stop) {
        (void)flags;
        (void)stop;
        if (result.numberOfRanges < 3) {
            return;
        }
        NSString *attrs = [ttml substringWithRange:[result rangeAtIndex:1]];
        if (attrs.length == 0 || [attrs hasSuffix:@"/"]) {
            return;
        }
        NSString *beginStr = AMCFExtractAttr(attrs, beginRegex);
        NSString *endStr = AMCFExtractAttr(attrs, endRegex);
        if (beginStr.length == 0 || endStr.length == 0) {
            return;
        }
        double b = AMCFParseTTMLTimestamp(beginStr);
        double e = AMCFParseTTMLTimestamp(endStr);
        if (b < 0.0 || e <= b) {
            return;
        }

        totalP++;
        NSString *innerXML = [ttml substringWithRange:[result rangeAtIndex:2]];
        NSString *stripped = [tagStripRegex stringByReplacingMatchesInString:innerXML
                                                                     options:0
                                                                       range:NSMakeRange(0, innerXML.length)
                                                                withTemplate:@""];
        NSString *plainText = [stripped stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

        BOOL isCreditAttr = ([attrs rangeOfString:@"Instrumental" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                             [attrs rangeOfString:@"Credit" options:NSCaseInsensitiveSearch].location != NSNotFound);
        BOOL skipped = isCreditAttr || AMCFIsNonVocalCreditOrMarker(plainText);
        if (skipped) {
            skippedCount++;
        } else {
            found = YES;
            if (b < minBegin) {
                minBegin = b;
            }
            if (e > maxEnd) {
                maxEnd = e;
            }
        }

        if (tailWindow) {
            NSString *cleanSnippet = [[plainText stringByReplacingOccurrencesOfString:@"\n" withString:@" "]
                                      stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
            if (cleanSnippet.length > 24) {
                cleanSnippet = [[cleanSnippet substringToIndex:24] stringByAppendingString:@"..."];
            }
            NSString *entry = [NSString stringWithFormat:@"[%.1f-%.1f %@ \"%@\"]",
                               b, e, skipped ? @"S" : @"K", cleanSnippet];
            [tailWindow addObject:entry];
            if (tailWindow.count > 3) {
                [tailWindow removeObjectAtIndex:0];
            }
        }
    }];

    if (outTailDiagnostics) {
        BOOL hasSongwriters = ([ttml rangeOfString:@"<songwriters" options:NSCaseInsensitiveSearch].location != NSNotFound);
        *outTailDiagnostics = [NSString stringWithFormat:@"p=%lu skip=%lu sw=%d tail=[%@]",
                               (unsigned long)totalP,
                               (unsigned long)skippedCount,
                               hasSongwriters ? 1 : 0,
                               [tailWindow componentsJoinedByString:@", "]];
    }

    if (!found || !isfinite(minBegin) || maxEnd <= 0.0) {
        return NO;
    }
    if (outFirstLyricStart) {
        *outFirstLyricStart = minBegin;
    }
    if (outLastLyricEnd) {
        *outLastLyricEnd = maxEnd;
    }
    return YES;
}

BOOL AMCFExtractLyricBoundsFromTTML(NSString * _Nullable ttml,
                                    double * _Nullable outFirstLyricStart,
                                    double * _Nullable outLastLyricEnd) {
    return AMCFParseTTMLInternal(ttml, outFirstLyricStart, outLastLyricEnd, NULL);
}

NSString *AMCFDescribeTTMLTailForDiagnostics(NSString * _Nullable ttml) {
    NSString *diag = nil;
    AMCFParseTTMLInternal(ttml, NULL, NULL, &diag);
    return diag ?: @"";
}
