#import <Foundation/Foundation.h>

#import "AMCFCrossfadeEngine.h"

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

extern NSString * const AMCFModuleVersion;
NSString *AMCFModuleBuildTimestamp(void);

extern NSString * const AMCFPrefDomain;
extern NSString * const AMCFHostPrefsDomain;
extern NSString * const AMCFStatusSnapshotPrefKey;

extern NSString * const AMCFKeyEnabled;
extern NSString * const AMCFKeyCrossfadeMode;
extern NSString * const AMCFKeyManualSeconds;
extern NSString * const AMCFKeyAutoMaxSeconds;
extern NSString * const AMCFKeyAutoDefaultSeconds;
extern NSString * const AMCFKeyCurveStyle;
extern NSString * const AMCFKeySkipSameAlbumSequential;
extern NSString * const AMCFKeyDebugLogging;

extern NSString * const AMCFModeAutoValue;
extern NSString * const AMCFModeManualValue;

extern NSString * const AMCFCurveEqualPowerValue;
extern NSString * const AMCFCurveLogExpValue;
extern NSString * const AMCFCurveSCurveValue;
extern NSString * const AMCFCurveLinearValue;

extern NSString * const AMCFPrefsChangedNotification;
extern NSString * const AMCFRequestStatusNotification;
extern NSString * const AMCFStatusUpdatedNotification;
extern NSString * const AMCFRequestClearLogsNotification;

NSString *AMCFPreferencesPath(void);
NSString *AMCFRawPreferencesPath(void);
NSDictionary<NSString *, id> *AMCFReadPreferencesDictionary(void);
BOOL AMCFWritePreferenceValue(NSString *key, _Nullable id value);

AMCFSettingsState *AMCFLoadSettingsState(void);
NSString *AMCFStringForCurveStyle(AMCFCurveStyle style);
AMCFCurveStyle AMCFCurveStyleFromString(NSString * _Nullable value);
NSString *AMCFDisplayNameForCurveStyle(AMCFCurveStyle style);

BOOL AMCFWriteStatusSnapshot(NSString *snapshot);
NSString * _Nullable AMCFReadStatusSnapshot(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
