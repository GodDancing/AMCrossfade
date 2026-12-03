#import "AMCFConstants.h"

#include <sys/stat.h>

#if defined(AMCF_USE_ROOTHIDE)
#if AMCF_USE_ROOTHIDE && __has_include(<roothide.h>)
#import <roothide.h>
#define AMCF_HAS_ROOTHIDE 1
#else
#define AMCF_HAS_ROOTHIDE 0
#endif
#elif __has_include(<roothide.h>)
#import <roothide.h>
#define AMCF_HAS_ROOTHIDE 1
#else
#define AMCF_HAS_ROOTHIDE 0
#endif

NSString * const AMCFModuleVersion = @"1.0.16";

NSString *AMCFModuleBuildTimestamp(void) {
    return [NSString stringWithFormat:@"%s %s", __DATE__, __TIME__];
}

NSString * const AMCFPrefDomain = @"com.goddancing.amcrossfadepref";
NSString * const AMCFHostPrefsDomain = @"com.apple.Music";
NSString * const AMCFStatusSnapshotPrefKey = @"AMCrossfadeStatusSnapshot";

NSString * const AMCFKeyEnabled = @"Enabled";
NSString * const AMCFKeyCrossfadeMode = @"CrossfadeMode";
NSString * const AMCFKeyManualSeconds = @"ManualSeconds";
NSString * const AMCFKeyAutoMaxSeconds = @"AutoMaxSeconds";
NSString * const AMCFKeyAutoDefaultSeconds = @"AutoDefaultSeconds";
NSString * const AMCFKeyCurveStyle = @"CurveStyle";
NSString * const AMCFKeyAtmosPolicy = @"AtmosPolicy";
NSString * const AMCFKeySkipSameAlbumSequential = @"SkipSameAlbumSequential";
NSString * const AMCFKeyDebugLogging = @"DebugLogging";

NSString * const AMCFModeAutoValue = @"auto";
NSString * const AMCFModeManualValue = @"manual";

NSString * const AMCFCurveEqualPowerValue = @"equal_power";
NSString * const AMCFCurveLogExpValue = @"log_exp";
NSString * const AMCFCurveSCurveValue = @"s_curve";
NSString * const AMCFCurveLinearValue = @"linear";

NSString * const AMCFAtmosSkipMismatchValue = @"skip_mismatch";
NSString * const AMCFAtmosOptimizeKeepValue = @"optimize_keep";
NSString * const AMCFAtmosForceStereoValue = @"force_stereo";

NSString * const AMCFPrefsChangedNotification = @"com.goddancing.amcrossfade.prefsChanged";
NSString * const AMCFRequestStatusNotification = @"com.goddancing.amcrossfade.requestStatus";
NSString * const AMCFStatusUpdatedNotification = @"com.goddancing.amcrossfade.statusUpdated";
NSString * const AMCFRequestClearLogsNotification = @"com.goddancing.amcrossfade.clearLogs";

static NSString *AMCFRootedPath(NSString *path) {
#if AMCF_HAS_ROOTHIDE
    const char *rooted = jbroot(path.UTF8String);
    if (rooted && rooted[0] != '\0') {
        return [NSString stringWithUTF8String:rooted] ?: path;
    }
#endif
    return path;
}

NSString *AMCFRawPreferencesPath(void) {
    return @"/var/mobile/Library/Preferences/com.goddancing.amcrossfadepref.plist";
}

NSString *AMCFPreferencesPath(void) {
    static NSString *path;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        path = AMCFRootedPath(AMCFRawPreferencesPath());
    });
    return path;
}

static NSDate *AMCFModificationDateForPath(NSString *path) {
    if (path.length == 0) {
        return nil;
    }
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    return attrs[NSFileModificationDate];
}

NSDictionary<NSString *, id> *AMCFReadPreferencesDictionary(void) {
    NSMutableDictionary<NSString *, id> *merged = [NSMutableDictionary dictionary];

    CFPreferencesAppSynchronize((__bridge CFStringRef)AMCFPrefDomain);
    CFDictionaryRef cfDict = CFPreferencesCopyMultiple(NULL,
                                                       (__bridge CFStringRef)AMCFPrefDomain,
                                                       kCFPreferencesCurrentUser,
                                                       kCFPreferencesAnyHost);
    if (cfDict) {
        if (CFGetTypeID(cfDict) == CFDictionaryGetTypeID()) {
            [merged addEntriesFromDictionary:(__bridge NSDictionary *)cfDict];
        }
        CFRelease(cfDict);
    }

    NSString *rootedPath = AMCFPreferencesPath();
    NSString *rawPath = AMCFRawPreferencesPath();
    NSDictionary *rootedDict = [NSDictionary dictionaryWithContentsOfFile:rootedPath];
    NSDictionary *rawDict = [rootedPath isEqualToString:rawPath]
        ? nil
        : [NSDictionary dictionaryWithContentsOfFile:rawPath];

    NSDate *rootedDate = AMCFModificationDateForPath(rootedPath);
    NSDate *rawDate = rawDict ? AMCFModificationDateForPath(rawPath) : nil;

    // Apply whichever plist was touched more recently on top of CFPreferences.
    if (rawDict && (!rootedDict || (rawDate && rootedDate && [rawDate compare:rootedDate] == NSOrderedDescending))) {
        if (rootedDict) {
            [merged addEntriesFromDictionary:rootedDict];
        }
        [merged addEntriesFromDictionary:rawDict];
    } else {
        if (rawDict) {
            [merged addEntriesFromDictionary:rawDict];
        }
        if (rootedDict) {
            [merged addEntriesFromDictionary:rootedDict];
        }
    }

    return [merged copy];
}

BOOL AMCFWritePreferenceValue(NSString *key, _Nullable id value) {
    if (key.length == 0) {
        return NO;
    }

    CFPreferencesSetAppValue((__bridge CFStringRef)key,
                             (__bridge CFPropertyListRef)value,
                             (__bridge CFStringRef)AMCFPrefDomain);
    BOOL cfOK = CFPreferencesAppSynchronize((__bridge CFStringRef)AMCFPrefDomain);

    NSString *plistPath = AMCFPreferencesPath();
    NSString *dir = [plistPath stringByDeletingLastPathComponent];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];

    NSMutableDictionary *dict = [[NSDictionary dictionaryWithContentsOfFile:plistPath] mutableCopy];
    if (![dict isKindOfClass:[NSMutableDictionary class]]) {
        dict = [AMCFReadPreferencesDictionary() mutableCopy];
    }
    if (!dict) {
        dict = [NSMutableDictionary dictionary];
    }

    if (value) {
        dict[key] = value;
    } else {
        [dict removeObjectForKey:key];
    }

    BOOL fileOK = [dict writeToFile:plistPath atomically:YES];
    if (fileOK) {
        chmod(plistPath.fileSystemRepresentation, 0644);
    }
    return fileOK || cfOK;
}

NSString *AMCFStringForCurveStyle(AMCFCurveStyle style) {
    switch (style) {
        case AMCFCurveStyleEqualPower:
            return AMCFCurveEqualPowerValue;
        case AMCFCurveStyleLogExp:
            return AMCFCurveLogExpValue;
        case AMCFCurveStyleSCurve:
            return AMCFCurveSCurveValue;
        case AMCFCurveStyleLinear:
            return AMCFCurveLinearValue;
    }
    return AMCFCurveEqualPowerValue;
}

AMCFCurveStyle AMCFCurveStyleFromString(NSString * _Nullable value) {
    if (![value isKindOfClass:[NSString class]]) {
        return AMCFCurveStyleEqualPower;
    }
    if ([value isEqualToString:AMCFCurveLogExpValue]) {
        return AMCFCurveStyleLogExp;
    }
    if ([value isEqualToString:AMCFCurveSCurveValue]) {
        return AMCFCurveStyleSCurve;
    }
    if ([value isEqualToString:AMCFCurveLinearValue]) {
        return AMCFCurveStyleLinear;
    }
    return AMCFCurveStyleEqualPower;
}

NSString *AMCFDisplayNameForCurveStyle(AMCFCurveStyle style) {
    switch (style) {
        case AMCFCurveStyleEqualPower:
            return @"等功率平滑 (macOS 原生)";
        case AMCFCurveStyleLogExp:
            return @"对数/指数 (动态感)";
        case AMCFCurveStyleSCurve:
            return @"S 型柔和曲线";
        case AMCFCurveStyleLinear:
            return @"线性渐变";
    }
    return @"等功率平滑 (macOS 原生)";
}

NSString *AMCFStringForAtmosPolicy(AMCFAtmosPolicy policy) {
    switch (policy) {
        case AMCFAtmosPolicySkipMismatch:
            return AMCFAtmosSkipMismatchValue;
        case AMCFAtmosPolicyOptimizeKeep:
            return AMCFAtmosOptimizeKeepValue;
        case AMCFAtmosPolicyForceStereo:
            return AMCFAtmosForceStereoValue;
    }
    return AMCFAtmosSkipMismatchValue;
}

AMCFAtmosPolicy AMCFAtmosPolicyFromString(NSString * _Nullable value) {
    if (![value isKindOfClass:[NSString class]]) {
        return AMCFAtmosPolicySkipMismatch;
    }
    if ([value isEqualToString:AMCFAtmosOptimizeKeepValue]) {
        return AMCFAtmosPolicyOptimizeKeep;
    }
    if ([value isEqualToString:AMCFAtmosForceStereoValue]) {
        return AMCFAtmosPolicyForceStereo;
    }
    return AMCFAtmosPolicySkipMismatch;
}

NSString *AMCFDisplayNameForAtmosPolicy(AMCFAtmosPolicy policy) {
    switch (policy) {
        case AMCFAtmosPolicySkipMismatch:
            return @"跳过渐变-立体声切换杜比时（保音质）";
        case AMCFAtmosPolicyOptimizeKeep:
            return @"强制渐变-重采样到48khz";
        case AMCFAtmosPolicyForceStereo:
            return @"强制渐变-关闭杜比全景声和空间音频效果";
    }
    return @"跳过渐变-立体声切换杜比时（保音质）";
}

AMCFSettingsState *AMCFLoadSettingsState(void) {
    AMCFSettingsState *settings = [[AMCFSettingsState alloc] init];
    NSDictionary<NSString *, id> *prefs = AMCFReadPreferencesDictionary();

    id enabledVal = prefs[AMCFKeyEnabled];
    if ([enabledVal respondsToSelector:@selector(boolValue)]) {
        settings.enabled = [enabledVal boolValue];
    }

    id modeVal = prefs[AMCFKeyCrossfadeMode];
    if ([modeVal isKindOfClass:[NSString class]] && [modeVal isEqualToString:AMCFModeManualValue]) {
        settings.mode = AMCFCrossfadeModeManual;
    } else {
        settings.mode = AMCFCrossfadeModeAuto;
    }

    id manualVal = prefs[AMCFKeyManualSeconds];
    if ([manualVal respondsToSelector:@selector(doubleValue)]) {
        settings.manualSeconds = AMCFClampDouble([manualVal doubleValue], 1.0, 60.0);
    }

    id autoMaxVal = prefs[AMCFKeyAutoMaxSeconds];
    if ([autoMaxVal respondsToSelector:@selector(doubleValue)]) {
        settings.autoMaxSeconds = AMCFClampDouble([autoMaxVal doubleValue], 3.0, 60.0);
    }

    id autoDefaultVal = prefs[AMCFKeyAutoDefaultSeconds];
    if ([autoDefaultVal respondsToSelector:@selector(doubleValue)]) {
        settings.autoDefaultSeconds = AMCFClampDouble([autoDefaultVal doubleValue], 1.0, 60.0);
    }

    settings.curveStyle = AMCFCurveStyleFromString(prefs[AMCFKeyCurveStyle]);
    settings.atmosPolicy = AMCFAtmosPolicyFromString(prefs[AMCFKeyAtmosPolicy]);

    id skipAlbumVal = prefs[AMCFKeySkipSameAlbumSequential];
    if ([skipAlbumVal respondsToSelector:@selector(boolValue)]) {
        settings.skipSameAlbumSequential = [skipAlbumVal boolValue];
    }

    id debugVal = prefs[AMCFKeyDebugLogging];
    if ([debugVal respondsToSelector:@selector(boolValue)]) {
        settings.debugLogging = [debugVal boolValue];
    }

    return settings;
}

BOOL AMCFWriteStatusSnapshot(NSString *snapshot) {
    if (snapshot.length == 0) {
        return NO;
    }
    CFPreferencesSetAppValue((__bridge CFStringRef)AMCFStatusSnapshotPrefKey,
                             (__bridge CFStringRef)snapshot,
                             (__bridge CFStringRef)AMCFHostPrefsDomain);
    return CFPreferencesAppSynchronize((__bridge CFStringRef)AMCFHostPrefsDomain);
}

NSString * _Nullable AMCFReadStatusSnapshot(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)AMCFHostPrefsDomain);
    CFPropertyListRef value = CFPreferencesCopyAppValue((__bridge CFStringRef)AMCFStatusSnapshotPrefKey,
                                                        (__bridge CFStringRef)AMCFHostPrefsDomain);
    if (!value) {
        return nil;
    }
    if (CFGetTypeID(value) == CFStringGetTypeID()) {
        return (__bridge_transfer NSString *)value;
    }
    CFRelease(value);
    return nil;
}
