#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#import "../Shared/AMCFConstants.h"
#import "../Shared/AMCFCrossfadeEngine.h"

static void AMCFAssertTrue(BOOL cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", msg);
        exit(1);
    }
}

static AMCFTrackInfo *MakeTrack(NSString *title,
                                NSString *artist,
                                NSString *albumID,
                                NSString *albumTitle,
                                NSInteger disc,
                                NSInteger trackNum,
                                double duration,
                                double firstLyric,
                                double lastLyric) {
    AMCFTrackInfo *t = [[AMCFTrackInfo alloc] init];
    t.title = title;
    t.artist = artist;
    t.albumID = albumID;
    t.albumTitle = albumTitle;
    t.discNumber = disc;
    t.trackNumber = trackNum;
    t.duration = duration;
    t.firstLyricStart = firstLyric;
    t.lastLyricEnd = lastLyric;
    return t;
}

static void TestCurves(void) {
    AMCFCurveStyle styles[] = {
        AMCFCurveStyleEqualPower,
        AMCFCurveStyleLogExp,
        AMCFCurveStyleSCurve,
        AMCFCurveStyleLinear,
    };

    for (size_t s = 0; s < sizeof(styles) / sizeof(styles[0]); s++) {
        AMCFCurveStyle style = styles[s];
        AMCFAssertTrue(fabs(AMCFVolumeForFadeIn(style, 0.0) - 0.0) < 1e-6, "fadeIn(0) == 0");
        AMCFAssertTrue(fabs(AMCFVolumeForFadeIn(style, 1.0) - 1.0) < 1e-6, "fadeIn(1) == 1");
        AMCFAssertTrue(fabs(AMCFVolumeForFadeOut(style, 0.0) - 1.0) < 1e-6, "fadeOut(0) == 1");
        AMCFAssertTrue(fabs(AMCFVolumeForFadeOut(style, 1.0) - 0.0) < 1e-6, "fadeOut(1) == 0");

        double prevIn = -1.0;
        double prevOut = 2.0;
        for (int i = 0; i <= 40; i++) {
            double p = (double)i / 40.0;
            double vi = AMCFVolumeForFadeIn(style, p);
            double vo = AMCFVolumeForFadeOut(style, p);
            AMCFAssertTrue(vi > prevIn, "fadeIn strictly monotonic");
            AMCFAssertTrue(vo < prevOut, "fadeOut strictly monotonic");
            prevIn = vi;
            prevOut = vo;

            if (style == AMCFCurveStyleEqualPower) {
                double energy = vi * vi + vo * vo;
                AMCFAssertTrue(fabs(energy - 1.0) < 1e-6, "EqualPower sin^2+cos^2 == 1");
            }
        }
    }
}

static void TestRampSegments(void) {
    AMCFCurveStyle styles[] = {
        AMCFCurveStyleEqualPower,
        AMCFCurveStyleLogExp,
        AMCFCurveStyleSCurve,
        AMCFCurveStyleLinear,
    };
    enum { count = 24 };

    for (size_t s = 0; s < sizeof(styles) / sizeof(styles[0]); s++) {
        for (int mode = 0; mode < 2; mode++) {
            BOOL isFadeIn = (mode == 0);
            AMCFRampSegment segs[count];
            AMCFGenerateRampSegments(styles[s], isFadeIn, count, segs);

            if (isFadeIn) {
                AMCFAssertTrue(fabsf(segs[0].startVolume - 0.0f) < 1e-6f, "ramp fadeIn starts at 0");
                AMCFAssertTrue(fabsf(segs[count - 1].endVolume - 1.0f) < 1e-6f, "ramp fadeIn ends at 1");
            } else {
                AMCFAssertTrue(fabsf(segs[0].startVolume - 1.0f) < 1e-6f, "ramp fadeOut starts at 1");
                AMCFAssertTrue(fabsf(segs[count - 1].endVolume - 0.0f) < 1e-6f, "ramp fadeOut ends at 0");
            }

            double sumDur = 0.0;
            for (NSUInteger i = 0; i < count; i++) {
                AMCFAssertTrue(segs[i].normalizedDuration > 0.0, "segment duration positive");
                if (i == 0) {
                    AMCFAssertTrue(fabs(segs[i].normalizedStart - 0.0) < 1e-9, "first start == 0");
                } else {
                    double prevEnd = segs[i - 1].normalizedStart + segs[i - 1].normalizedDuration;
                    AMCFAssertTrue(fabs(segs[i].normalizedStart - prevEnd) < 1e-9, "segments contiguous time");
                    AMCFAssertTrue(fabsf(segs[i].startVolume - segs[i - 1].endVolume) < 1e-5f, "segments contiguous volume");
                }
                sumDur += segs[i].normalizedDuration;
            }
            AMCFAssertTrue(fabs(sumDur - 1.0) < 1e-6, "segment normalized durations sum to 1");
        }
    }
}

static void TestTTMLBounds(void) {
    NSString *ttml1 =
        @"<tt><body><div>"
        @"<p begin=\"00:00:12.500\" end=\"00:00:16.200\">First</p>"
        @"<p begin=\"00:03:40.000\" end=\"00:03:45.750\">Last</p>"
        @"<p begin=\"00:03:46.000\" end=\"00:03:59.000\" itunes:songPart=\"Instrumental\">Inst</p>"
        @"</div></body></tt>";
    double first = -1.0;
    double last = -1.0;
    AMCFAssertTrue(AMCFExtractLyricBoundsFromTTML(ttml1, &first, &last), "TTML HH:MM:SS parse");
    AMCFAssertTrue(fabs(first - 12.5) < 1e-6, "TTML first lyric start");
    AMCFAssertTrue(fabs(last - 225.75) < 1e-6, "TTML last lyric end ignores Instrumental");

    NSString *ttml2 =
        @"<tt><body><div>"
        @"<p begin=\"01:05.250\" end=\"01:08.500\">Line 1</p>"
        @"<p begin=\"12500ms\" end=\"15s\">Line 2</p>"
        @"</div></body></tt>";
    AMCFAssertTrue(AMCFExtractLyricBoundsFromTTML(ttml2, &first, &last), "TTML MM:SS + ms/s parse");
    AMCFAssertTrue(fabs(first - 12.5) < 1e-6, "TTML min begin 12500ms");
    AMCFAssertTrue(fabs(last - 68.5) < 1e-6, "TTML max end 01:08.500");

    AMCFAssertTrue(!AMCFExtractLyricBoundsFromTTML(nil, &first, &last), "nil TTML returns NO");
    AMCFAssertTrue(!AMCFExtractLyricBoundsFromTTML(@"", &first, &last), "empty TTML returns NO");
    AMCFAssertTrue(!AMCFExtractLyricBoundsFromTTML(@"<tt><body><p begin=\"abc\" end=\"def\"/></body></tt>", &first, &last),
                   "invalid/self-closing TTML returns NO");

    NSString *ttmlCredits =
        @"<tt><body><div>"
        @"<p begin=\"00:00:02.000\" end=\"00:00:05.000\">作词：张三</p>"
        @"<p begin=\"00:00:10.000\" end=\"00:00:15.000\"><span begin=\"00:00:10.000\" end=\"00:00:15.000\">我在制作一个梦</span></p>"
        @"<p begin=\"00:03:10.000\" end=\"00:03:16.500\">真实最后一句歌词</p>"
        @"<p begin=\"00:03:20.000\" end=\"00:03:35.000\"><span>创作者：李四</span></p>"
        @"<p begin=\"00:03:36.000\" end=\"00:03:40.000\">Written by: John Doe</p>"
        @"<p begin=\"00:03:41.000\" end=\"00:03:50.000\">纯音乐</p>"
        @"</div></body></tt>";
    AMCFAssertTrue(AMCFExtractLyricBoundsFromTTML(ttmlCredits, &first, &last), "TTML with credits parses");
    AMCFAssertTrue(fabs(first - 10.0) < 1e-6, "TTML ignores leading credit and preserves normal lyric starting with 我在制作");
    AMCFAssertTrue(fabs(last - 196.5) < 1e-6, "TTML ignores trailing 创作者/Written by/纯音乐 lines");

    NSString *tailDiag = AMCFDescribeTTMLTailForDiagnostics(ttmlCredits);
    AMCFAssertTrue([tailDiag containsString:@"p=6"], "TTML diag reports total timed p count");
    AMCFAssertTrue([tailDiag containsString:@"skip=4"], "TTML diag reports skipped count");
    AMCFAssertTrue([tailDiag containsString:@"sw=0"], "TTML diag reports songwriters presence");
    AMCFAssertTrue([tailDiag containsString:@"S \"创作者：李四\""], "TTML diag includes skipped tail credit");
}

static void TestSameAlbumSequential(void) {
    AMCFTrackInfo *a1 = MakeTrack(@"One", @"Artist", @"alb-1", @"Album", 1, 1, 200.0, -1, -1);
    AMCFTrackInfo *a2 = MakeTrack(@"Two", @"Artist", @"alb-1", @"Album", 1, 2, 200.0, -1, -1);
    AMCFTrackInfo *a3 = MakeTrack(@"Three", @"Artist", @"alb-1", @"Album", 1, 3, 200.0, -1, -1);
    AMCFTrackInfo *d2 = MakeTrack(@"D2T2", @"Artist", @"alb-1", @"Album", 2, 2, 200.0, -1, -1);
    AMCFTrackInfo *other = MakeTrack(@"Other", @"Artist", @"alb-2", @"Other", 1, 2, 200.0, -1, -1);

    AMCFAssertTrue(AMCFShouldTreatAsSameAlbumSequential(a1, a2), "same album consecutive track -> YES");
    AMCFAssertTrue(!AMCFShouldTreatAsSameAlbumSequential(a1, a3), "non-consecutive track -> NO");
    AMCFAssertTrue(!AMCFShouldTreatAsSameAlbumSequential(a1, d2), "different disc -> NO");
    AMCFAssertTrue(!AMCFShouldTreatAsSameAlbumSequential(a1, other), "different album -> NO");
}

static void TestTransitionPlans(void) {
    AMCFSettingsState *cfg = [[AMCFSettingsState alloc] init];
    AMCFPlaybackContext *ctx = [[AMCFPlaybackContext alloc] init];

    AMCFTrackInfo *outNormal = MakeTrack(@"A", @"X", @"alb1", @"Alb1", 1, 1, 210.0, 10.0, 204.0);
    AMCFTrackInfo *inDiffAlbum = MakeTrack(@"B", @"Y", @"alb2", @"Alb2", 1, 5, 220.0, 3.0, 210.0);

    // Disabled
    cfg.enabled = NO;
    AMCFTransitionPlan *p = AMCFComputeTransitionPlan(outNormal, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(!p.enabled && [p.reason isEqualToString:@"disabled"], "disabled plan");
    cfg.enabled = YES;

    // Repeat one
    ctx.isRepeatOne = YES;
    p = AMCFComputeTransitionPlan(outNormal, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(!p.enabled && [p.reason isEqualToString:@"repeat-one"], "repeat-one skip");
    ctx.isRepeatOne = NO;

    // External playback
    ctx.isExternalPlayback = YES;
    p = AMCFComputeTransitionPlan(outNormal, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(!p.enabled && [p.reason isEqualToString:@"external-playback"], "external-playback skip");
    ctx.isExternalPlayback = NO;

    // Track too short
    AMCFTrackInfo *shortOut = MakeTrack(@"S1", @"X", @"a", @"A", 1, 1, 14.0, -1, -1);
    AMCFTrackInfo *shortIn = MakeTrack(@"S2", @"Y", @"b", @"B", 1, 1, 11.0, -1, -1);
    p = AMCFComputeTransitionPlan(shortOut, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(!p.enabled && [p.reason isEqualToString:@"track-too-short"], "outgoing < 15s skip");
    p = AMCFComputeTransitionPlan(outNormal, shortIn, ctx, cfg);
    AMCFAssertTrue(!p.enabled && [p.reason isEqualToString:@"track-too-short"], "incoming < 12s skip");

    // Same album sequential: skipped when !isShuffle, enabled when isShuffle
    AMCFTrackInfo *seqNext = MakeTrack(@"Next", @"X", @"alb1", @"Alb1", 1, 2, 200.0, 4.0, 190.0);
    cfg.skipSameAlbumSequential = YES;
    ctx.isShuffle = NO;
    p = AMCFComputeTransitionPlan(outNormal, seqNext, ctx, cfg);
    AMCFAssertTrue(!p.enabled && [p.reason isEqualToString:@"same-album-sequential"], "same-album sequential skip");
    ctx.isShuffle = YES;
    p = AMCFComputeTransitionPlan(outNormal, seqNext, ctx, cfg);
    AMCFAssertTrue(p.enabled, "shuffle allows same-album crossfade");
    ctx.isShuffle = NO;

    // Manual mode clamp & 0.45 cap
    cfg.mode = AMCFCrossfadeModeManual;
    cfg.manualSeconds = 11.0;
    AMCFTrackInfo *capOut = MakeTrack(@"CapOut", @"X", @"a1", @"A1", 1, 1, 20.0, -1, -1); // 0.45 * 20 = 9.0
    p = AMCFComputeTransitionPlan(capOut, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(p.enabled && !p.isAutoMode && [p.reason isEqualToString:@"manual"], "manual plan active");
    AMCFAssertTrue(fabs(p.duration - 9.0) < 1e-6, "manual capped by 0.45 * duration");

    // Auto mode branches
    cfg.mode = AMCFCrossfadeModeAuto;
    cfg.autoDefaultSeconds = 5.0;
    cfg.autoMaxSeconds = 10.0;

    // Tight outro: outroTail = 1.0 < 1.8 -> 1.5 + 0.4 = 1.9
    AMCFTrackInfo *tightOut = MakeTrack(@"Tight", @"X", @"a1", @"A1", 1, 1, 200.0, 5.0, 199.0);
    p = AMCFComputeTransitionPlan(tightOut, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(p.enabled && [p.reason isEqualToString:@"auto-tight-outro"] && fabs(p.duration - 1.9) < 1e-6,
                   "auto-tight-outro");

    // Normal outro: outroTail = 6.0 -> 5.1
    AMCFTrackInfo *matchOut = MakeTrack(@"Match", @"X", @"a1", @"A1", 1, 1, 200.0, 5.0, 194.0);
    p = AMCFComputeTransitionPlan(matchOut, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(p.enabled && [p.reason isEqualToString:@"auto-outro-match"] && fabs(p.duration - 5.1) < 1e-6,
                   "auto-outro-match");

    // Long outro: outroTail = 14.0 -> 6.8 + 6.0 * 0.35 = 8.9 (note incoming firstLyricStart = 3.0 >= 1.5 and < 4.0)
    AMCFTrackInfo *longOut = MakeTrack(@"LongOut", @"X", @"a1", @"A1", 1, 1, 200.0, 5.0, 186.0);
    p = AMCFComputeTransitionPlan(longOut, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(p.enabled && [p.reason isEqualToString:@"auto-long-outro"] && fabs(p.duration - 8.9) < 1e-6,
                   "auto-long-outro");

    // Vocal protect: incoming firstLyricStart = 0.5 < 1.5 -> vocalSafe = fmax(2.0, 6.0 * 0.7 = 4.2) = 4.2 < 5.1
    AMCFTrackInfo *quickVocalIn = MakeTrack(@"Quick", @"Y", @"a2", @"A2", 1, 1, 200.0, 0.5, 190.0);
    p = AMCFComputeTransitionPlan(matchOut, quickVocalIn, ctx, cfg);
    AMCFAssertTrue(p.enabled && [p.reason isEqualToString:@"auto-vocal-protect"] && fabs(p.duration - 4.2) < 1e-6,
                   "auto-vocal-protect");

    // Intro-outro bridge: outroTail = 8.0 (6.8) & incoming firstLyricStart = 9.0 -> min(8,9)*0.9 = 7.2 > 6.8
    AMCFTrackInfo *bridgeOut = MakeTrack(@"BrOut", @"X", @"a1", @"A1", 1, 1, 200.0, 5.0, 192.0);
    AMCFTrackInfo *bridgeIn = MakeTrack(@"BrIn", @"Y", @"a2", @"A2", 1, 1, 200.0, 9.0, 190.0);
    p = AMCFComputeTransitionPlan(bridgeOut, bridgeIn, ctx, cfg);
    AMCFAssertTrue(p.enabled && [p.reason isEqualToString:@"auto-intro-outro-bridge"] && fabs(p.duration - 7.2) < 1e-6,
                   "auto-intro-outro-bridge");

    // No-lyric fallbacks: short (<90s), mid (90..240s), long (>240s)
    AMCFTrackInfo *noLyricShort = MakeTrack(@"NLS", @"X", @"a1", @"A1", 1, 1, 70.0, -1, -1);
    p = AMCFComputeTransitionPlan(noLyricShort, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(p.enabled && [p.reason isEqualToString:@"auto-short-duration-fallback"] && fabs(p.duration - 3.0) < 1e-6,
                   "auto-short-duration-fallback");

    AMCFTrackInfo *noLyricMid = MakeTrack(@"NLM", @"X", @"a1", @"A1", 1, 1, 180.0, -1, -1);
    p = AMCFComputeTransitionPlan(noLyricMid, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(p.enabled && [p.reason isEqualToString:@"auto-default-fallback"] && fabs(p.duration - 5.0) < 1e-6,
                   "auto-default-fallback");

    AMCFTrackInfo *noLyricLong = MakeTrack(@"NLL", @"X", @"a1", @"A1", 1, 1, 300.0, -1, -1);
    p = AMCFComputeTransitionPlan(noLyricLong, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(p.enabled && [p.reason isEqualToString:@"auto-long-duration-fallback"] && fabs(p.duration - 6.5) < 1e-6,
                   "auto-long-duration-fallback");

    // Widened 60s support while preserving 0.45 * duration safety cap
    cfg.mode = AMCFCrossfadeModeManual;
    cfg.manualSeconds = 45.0;
    AMCFTrackInfo *longManualOut = MakeTrack(@"LongManualOut", @"X", @"a1", @"A1", 1, 1, 200.0, -1, -1); // 0.45*200=90
    p = AMCFComputeTransitionPlan(longManualOut, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(p.enabled && fabs(p.duration - 45.0) < 1e-6, "manual 45s allowed up to 60s");

    cfg.manualSeconds = 60.0;
    AMCFTrackInfo *midManualOut = MakeTrack(@"MidManualOut", @"X", @"a1", @"A1", 1, 1, 100.0, -1, -1); // 0.45*100=45
    p = AMCFComputeTransitionPlan(midManualOut, inDiffAlbum, ctx, cfg);
    AMCFAssertTrue(p.enabled && fabs(p.duration - 45.0) < 1e-6, "60s setting still capped by 0.45 * duration");

    cfg.mode = AMCFCrossfadeModeAuto;
    cfg.autoMaxSeconds = 60.0;
    cfg.autoDefaultSeconds = 5.0;
    AMCFTrackInfo *veryLongOut = MakeTrack(@"VeryLongOut", @"X", @"a1", @"A1", 1, 1, 300.0, 5.0, 220.0); // outroTail=80
    p = AMCFComputeTransitionPlan(veryLongOut, bridgeIn, ctx, cfg); // 6.8 + 72*0.35 = 32.0
    AMCFAssertTrue(p.enabled && fabs(p.duration - 32.0) < 1e-6, "auto mode can exceed 12s when autoMaxSeconds is 60s");

    // Curve helpers roundtrip check
    AMCFAssertTrue(AMCFCurveStyleFromString(AMCFStringForCurveStyle(AMCFCurveStyleLogExp)) == AMCFCurveStyleLogExp,
                   "curve string roundtrip");
}

static void TestAtmosPolicies(void) {
    AMCFAssertTrue(AMCFAtmosPolicyFromString(nil) == AMCFAtmosPolicySkipMismatch, "nil atmos policy -> default skip_mismatch");
    AMCFAssertTrue(AMCFAtmosPolicyFromString(@"unknown") == AMCFAtmosPolicySkipMismatch, "unknown atmos policy -> default skip_mismatch");
    AMCFAssertTrue(AMCFAtmosPolicyFromString(AMCFStringForAtmosPolicy(AMCFAtmosPolicySkipMismatch)) == AMCFAtmosPolicySkipMismatch,
                   "skip_mismatch roundtrip");
    AMCFAssertTrue(AMCFAtmosPolicyFromString(AMCFStringForAtmosPolicy(AMCFAtmosPolicyOptimizeKeep)) == AMCFAtmosPolicyOptimizeKeep,
                   "optimize_keep roundtrip");
    AMCFAssertTrue(AMCFAtmosPolicyFromString(AMCFStringForAtmosPolicy(AMCFAtmosPolicyForceStereo)) == AMCFAtmosPolicyForceStereo,
                   "force_stereo roundtrip");

    AMCFSettingsState *cfg = [[AMCFSettingsState alloc] init];
    AMCFAssertTrue(cfg.atmosPolicy == AMCFAtmosPolicySkipMismatch, "default settings atmosPolicy is skip_mismatch");
    cfg.mode = AMCFCrossfadeModeAuto;
    cfg.autoDefaultSeconds = 5.0;
    cfg.autoMaxSeconds = 10.0;

    AMCFPlaybackContext *ctx = [[AMCFPlaybackContext alloc] init];

    AMCFTrackInfo *stereoOut = MakeTrack(@"StereoOut", @"A", @"a1", @"Alb1", 1, 1, 210.0, 5.0, 198.0);
    stereoOut.isSpatialAudio = NO;
    stereoOut.spatialMetadataKnown = YES;

    AMCFTrackInfo *atmosIn = MakeTrack(@"AtmosIn", @"B", @"a2", @"Alb2", 1, 1, 220.0, 8.0, 210.0);
    atmosIn.isSpatialAudio = YES;
    atmosIn.spatialMetadataKnown = YES;

    AMCFTrackInfo *atmosOut = MakeTrack(@"AtmosOut", @"C", @"a3", @"Alb3", 1, 1, 215.0, 6.0, 200.0);
    atmosOut.isSpatialAudio = YES;
    atmosOut.spatialMetadataKnown = YES;

    AMCFTrackInfo *stereoIn = MakeTrack(@"StereoIn", @"D", @"a4", @"Alb4", 1, 1, 205.0, 5.0, 195.0);
    stereoIn.isSpatialAudio = NO;
    stereoIn.spatialMetadataKnown = YES;

    AMCFTrackInfo *unknownIn = MakeTrack(@"UnknownIn", @"E", @"a5", @"Alb5", 1, 1, 205.0, 5.0, 195.0);
    unknownIn.isSpatialAudio = NO;
    unknownIn.spatialMetadataKnown = NO;

    // Under skip_mismatch: Stereo -> Atmos and Atmos -> Stereo are skipped; matched formats & unknown still crossfade.
    cfg.atmosPolicy = AMCFAtmosPolicySkipMismatch;
    AMCFTransitionPlan *p = AMCFComputeTransitionPlan(stereoOut, atmosIn, ctx, cfg);
    AMCFAssertTrue(!p.enabled && [p.reason isEqualToString:@"atmos-stereo-mismatch"], "skip_mismatch skips stereo -> atmos");

    p = AMCFComputeTransitionPlan(atmosOut, stereoIn, ctx, cfg);
    AMCFAssertTrue(!p.enabled && [p.reason isEqualToString:@"atmos-stereo-mismatch"], "skip_mismatch skips atmos -> stereo");

    p = AMCFComputeTransitionPlan(stereoOut, stereoIn, ctx, cfg);
    AMCFAssertTrue(p.enabled, "skip_mismatch allows stereo -> stereo");

    p = AMCFComputeTransitionPlan(atmosOut, atmosIn, ctx, cfg);
    AMCFAssertTrue(p.enabled, "skip_mismatch allows atmos -> atmos");

    p = AMCFComputeTransitionPlan(stereoOut, unknownIn, ctx, cfg);
    AMCFAssertTrue(p.enabled, "skip_mismatch does not false-skip when spatial metadata unknown");

    // Under optimize_keep & force_stereo: mixed stereo <-> atmos stays enabled
    cfg.atmosPolicy = AMCFAtmosPolicyOptimizeKeep;
    p = AMCFComputeTransitionPlan(stereoOut, atmosIn, ctx, cfg);
    AMCFAssertTrue(p.enabled, "optimize_keep keeps stereo -> atmos crossfade enabled");

    cfg.atmosPolicy = AMCFAtmosPolicyForceStereo;
    p = AMCFComputeTransitionPlan(atmosOut, stereoIn, ctx, cfg);
    AMCFAssertTrue(p.enabled, "force_stereo keeps atmos -> stereo crossfade enabled");
}

static void TestAdvanceTimeCalculation(void) {
    CMTime tValid = AMCFComputeAdvanceTimeForOverlappedPlayback(258.9, 6.0);
    AMCFAssertTrue(CMTIME_IS_NUMERIC(tValid), "258.9s track with 6s crossfade yields numeric advanceTime");
    double sec = CMTimeGetSeconds(tValid);
    AMCFAssertTrue(fabs(sec - 252.9) < 1e-3, "advanceTime equals outgoingDuration - crossfadeDuration (252.9s)");
    AMCFAssertTrue(fabs(sec - 6.0) > 1.0, "advanceTime must not equal crossfadeDuration");

    CMTime tZero = AMCFComputeAdvanceTimeForOverlappedPlayback(200.0, 0.0);
    AMCFAssertTrue(!CMTIME_IS_VALID(tZero), "0s crossfade yields kCMTimeInvalid");

    CMTime tTooShort1 = AMCFComputeAdvanceTimeForOverlappedPlayback(5.0, 6.0);
    AMCFAssertTrue(!CMTIME_IS_VALID(tTooShort1), "track shorter than crossfade yields kCMTimeInvalid");

    CMTime tTooShort2 = AMCFComputeAdvanceTimeForOverlappedPlayback(6.3, 6.0);
    AMCFAssertTrue(!CMTIME_IS_VALID(tTooShort2), "track <= crossfade + 0.5s yields kCMTimeInvalid");
}

int main(void) {
    @autoreleasepool {
        TestCurves();
        TestRampSegments();
        TestTTMLBounds();
        TestSameAlbumSequential();
        TestTransitionPlans();
        TestAtmosPolicies();
        TestAdvanceTimeCalculation();
        printf("All AMCrossfadeEngine unit tests passed!\n");
    }
    return 0;
}
