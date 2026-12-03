#import "AMCrossfadeRootController.h"

#include <math.h>
#import <CoreFoundation/CoreFoundation.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>

#import "AMCFConstants.h"
#import "AMCFCrossfadeEngine.h"

@interface AMCrossfadeRootController ()
@property (nonatomic, copy) NSString *cachedSnapshot;
@property (nonatomic, assign) BOOL observerRegistered;
- (id)readPreferenceValue:(PSSpecifier *)specifier;
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier;
- (void)promptManualInputForSliderSpecifier:(PSSpecifier *)specifier;
@end

@interface AMCFDecimalSliderCell : PSTableCell
@end

@implementation AMCFDecimalSliderCell {
    UILabel *_amcfTitleLabel;
    UISlider *_amcfSlider;
    UIButton *_amcfValueButton;
    BOOL _amcfSubviewsBuilt;
}

- (void)amcfEnsureSubviewsBuilt {
    if (_amcfSubviewsBuilt) {
        return;
    }
    _amcfSubviewsBuilt = YES;
    self.selectionStyle = UITableViewCellSelectionStyleNone;

    _amcfTitleLabel = [[UILabel alloc] init];
    _amcfTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _amcfTitleLabel.font = [UIFont systemFontOfSize:16.0];
    _amcfTitleLabel.textColor = [UIColor labelColor];
    _amcfTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_amcfTitleLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_amcfTitleLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.contentView addSubview:_amcfTitleLabel];

    _amcfSlider = [[UISlider alloc] init];
    _amcfSlider.translatesAutoresizingMaskIntoConstraints = NO;
    _amcfSlider.continuous = YES;
    [_amcfSlider addTarget:self action:@selector(amcfSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [_amcfSlider addTarget:self
                    action:@selector(amcfSliderCommitted:)
          forControlEvents:(UIControlEventTouchUpInside |
                            UIControlEventTouchUpOutside |
                            UIControlEventTouchCancel)];
    [self.contentView addSubview:_amcfSlider];

    _amcfValueButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _amcfValueButton.translatesAutoresizingMaskIntoConstraints = NO;
    _amcfValueButton.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:14.0 weight:UIFontWeightMedium];
    [_amcfValueButton setTitleColor:[UIColor systemBlueColor] forState:UIControlStateNormal];
    [_amcfValueButton setTitleColor:[[UIColor systemBlueColor] colorWithAlphaComponent:0.45] forState:UIControlStateHighlighted];
    _amcfValueButton.backgroundColor = [UIColor secondarySystemFillColor];
    _amcfValueButton.layer.cornerRadius = 8.0;
    _amcfValueButton.clipsToBounds = YES;
    [_amcfValueButton addTarget:self action:@selector(amcfValueButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:_amcfValueButton];

    NSLayoutConstraint *minHeight = [self.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:44.0];
    minHeight.priority = UILayoutPriorityDefaultHigh;

    [NSLayoutConstraint activateConstraints:@[
        minHeight,
        [_amcfTitleLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16.0],
        [_amcfTitleLabel.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
        [_amcfTitleLabel.widthAnchor constraintGreaterThanOrEqualToConstant:64.0],

        [_amcfSlider.leadingAnchor constraintEqualToAnchor:_amcfTitleLabel.trailingAnchor constant:12.0],
        [_amcfSlider.trailingAnchor constraintEqualToAnchor:_amcfValueButton.leadingAnchor constant:-12.0],
        [_amcfSlider.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],

        [_amcfValueButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16.0],
        [_amcfValueButton.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
        [_amcfValueButton.widthAnchor constraintEqualToConstant:68.0],
        [_amcfValueButton.heightAnchor constraintEqualToConstant:28.0],
    ]];
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier specifier:specifier];
    if (self) {
        [self amcfEnsureSubviewsBuilt];
        [self refreshCellContentsWithSpecifier:specifier];
    }
    return self;
}

- (void)amcfUpdateButtonTitleWithValue:(double)value {
    [_amcfValueButton setTitle:[NSString stringWithFormat:@"%.1f 秒", value] forState:UIControlStateNormal];
}

- (void)amcfSliderChanged:(UISlider *)slider {
    double snapped = round(AMCFClampDouble(slider.value, slider.minimumValue, slider.maximumValue) * 10.0) / 10.0;
    [self amcfUpdateButtonTitleWithValue:snapped];
}

- (void)amcfSliderCommitted:(UISlider *)slider {
    double snapped = round(AMCFClampDouble(slider.value, slider.minimumValue, slider.maximumValue) * 10.0) / 10.0;
    slider.value = (float)snapped;
    [self amcfUpdateButtonTitleWithValue:snapped];
    id target = self.cellTarget ?: self.specifier.target;
    if ([target respondsToSelector:@selector(setPreferenceValue:specifier:)] && self.specifier) {
        [target setPreferenceValue:@(snapped) specifier:self.specifier];
    }
}

- (void)amcfValueButtonTapped {
    id target = self.cellTarget ?: self.specifier.target;
    if ([target respondsToSelector:@selector(promptManualInputForSliderSpecifier:)] && self.specifier) {
        [target promptManualInputForSliderSpecifier:self.specifier];
    }
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    [self amcfEnsureSubviewsBuilt];
    self.textLabel.hidden = YES;
    self.detailTextLabel.hidden = YES;

    if (!specifier) {
        return;
    }
    _amcfTitleLabel.text = specifier.name ?: @"";

    id minProp = [specifier propertyForKey:PSControlMinimumKey];
    id maxProp = [specifier propertyForKey:PSControlMaximumKey];
    double minVal = [minProp respondsToSelector:@selector(doubleValue)] ? [minProp doubleValue] : 1.0;
    double maxVal = [maxProp respondsToSelector:@selector(doubleValue)] ? [maxProp doubleValue] : 60.0;

    id target = self.cellTarget ?: specifier.target;
    id rawVal = [target respondsToSelector:@selector(readPreferenceValue:)]
        ? [target readPreferenceValue:specifier]
        : [specifier propertyForKey:PSDefaultValueKey];
    double current = [rawVal respondsToSelector:@selector(doubleValue)] ? [rawVal doubleValue] : minVal;
    double snapped = round(AMCFClampDouble(current, minVal, maxVal) * 10.0) / 10.0;

    _amcfSlider.minimumValue = (float)minVal;
    _amcfSlider.maximumValue = (float)maxVal;
    _amcfSlider.value = (float)snapped;
    [self amcfUpdateButtonTitleWithValue:snapped];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.textLabel.hidden = YES;
    self.detailTextLabel.hidden = YES;
}

@end

static void AMCFPrefStatusUpdatedCallback(CFNotificationCenterRef center,
                                          void *observer,
                                          CFStringRef name,
                                          const void *object,
                                          CFDictionaryRef userInfo);

@implementation AMCrossfadeRootController

- (void)dealloc {
    [self unregisterStatusObserver];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self registerStatusObserver];
    [self updateAutoInfoBarButton];
    self.cachedSnapshot = AMCFReadStatusSnapshot();
    [self requestLiveStatusFromMusic];
}

- (void)reloadSpecifiers {
    [super reloadSpecifiers];
    [self updateAutoInfoBarButton];
}

- (void)updateAutoInfoBarButton {
    AMCFSettingsState *settings = AMCFLoadSettingsState();
    if (settings.enabled && settings.mode == AMCFCrossfadeModeAuto) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:20.0
                                                                                          weight:UIImageSymbolWeightRegular];
        UIImage *icon = [[UIImage systemImageNamed:@"exclamationmark.circle" withConfiguration:cfg]
                         imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithImage:icon
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(showAutoModeInfo:)];
        item.tintColor = [UIColor systemBlueColor];
        item.accessibilityLabel = @"自动模式切歌说明";
        self.navigationItem.rightBarButtonItem = item;
    } else {
        self.navigationItem.rightBarButtonItem = nil;
    }
}

- (void)showAutoModeInfo:(id)sender {
    NSString *message =
        @"具体怎么影响切歌时间（仅自动模式生效）：\n\n"
        @"• 尾奏很短（唱完不到 1.8 秒就结束了）\n"
        @"  只提前 1.5 ~ 2.2 秒切，避免刚唱完就和下一首混成一团。\n\n"
        @"• 尾奏适中（1.8 ~ 8 秒）\n"
        @"  按尾奏长度的 85% 提前切，利用唱完后的纯音乐自然过渡。\n\n"
        @"• 尾奏很长（超过 8 秒）\n"
        @"  会适度拉长过渡时长，并逐渐向你设置的「自动上限」靠拢。\n\n"
        @"• 下一首一上来就开口唱（前奏不到 1.5 秒）\n"
        @"  即使上一首尾奏长，也会刻意压短交叉（不超过 max(2.0 秒, 尾奏×70%)），防止人声刚开口就被盖住或打架。\n\n"
        @"• 两首歌都有较长纯音乐（尾奏和前奏都 ≥ 4 秒）\n"
        @"  取两者较短那一段的 90% 来做更长过渡，让两段纯音乐自然融合。\n\n"
        @"• 无同步歌词数据时\n"
        @"  按「自动基准」过渡（< 90 秒短曲最多 3.0 秒，> 240 秒长曲 +1.5 秒）；最终均不超过「自动上限」与较短曲目的 45%。";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自动模式切歌说明"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)promptManualInputForSliderSpecifier:(PSSpecifier *)specifier {
    if (!specifier) {
        return;
    }
    NSString *key = [specifier propertyForKey:PSKeyNameKey];
    id minProp = [specifier propertyForKey:PSControlMinimumKey];
    id maxProp = [specifier propertyForKey:PSControlMaximumKey];
    double minVal = [minProp respondsToSelector:@selector(doubleValue)]
        ? [minProp doubleValue]
        : ([key isEqualToString:AMCFKeyAutoMaxSeconds] ? 3.0 : 1.0);
    double maxVal = [maxProp respondsToSelector:@selector(doubleValue)] ? [maxProp doubleValue] : 60.0;
    id curObj = [self readPreferenceValue:specifier];
    double currentVal = [curObj respondsToSelector:@selector(doubleValue)] ? [curObj doubleValue] : minVal;

    NSString *label = specifier.name.length > 0 ? specifier.name : @"过渡时长";
    NSString *title = [NSString stringWithFormat:@"输入%@", label];
    NSString *msg = [NSString stringWithFormat:@"请输入 %.1f ~ %.1f 之间的秒数（最小单位 0.1 秒）", minVal, maxVal];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.keyboardType = UIKeyboardTypeDecimalPad;
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.placeholder = [NSString stringWithFormat:@"%.1f", currentVal];
        textField.text = [NSString stringWithFormat:@"%.1f", currentVal];
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];

    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        NSString *rawText = alert.textFields.firstObject.text ?: @"";
        NSString *normalized = [[rawText stringByReplacingOccurrencesOfString:@"，" withString:@"."]
                                stringByReplacingOccurrencesOfString:@"。" withString:@"."];
        normalized = [normalized stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

        NSScanner *scanner = [NSScanner scannerWithString:normalized];
        double parsed = 0.0;
        if (normalized.length == 0 || ![scanner scanDouble:&parsed] || !scanner.isAtEnd || !isfinite(parsed)) {
            UIAlertController *err = [UIAlertController alertControllerWithTitle:@"输入无效"
                                                                           message:[NSString stringWithFormat:@"请输入 %.1f ~ %.1f 之间的有效数字，例如 5.5。", minVal, maxVal]
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [err addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [strongSelf presentViewController:err animated:YES completion:nil];
            return;
        }

        double snapped = round(AMCFClampDouble(parsed, minVal, maxVal) * 10.0) / 10.0;
        [strongSelf setPreferenceValue:@(snapped) specifier:specifier];
        [strongSelf reloadSpecifier:specifier animated:NO];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self unregisterStatusObserver];
}

- (void)registerStatusObserver {
    if (self.observerRegistered) {
        return;
    }
    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    CFNotificationCenterAddObserver(center,
                                    (__bridge const void *)self,
                                    AMCFPrefStatusUpdatedCallback,
                                    (__bridge CFStringRef)AMCFStatusUpdatedNotification,
                                    NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleAppWillEnterForeground:)
                                                 name:UIApplicationWillEnterForegroundNotification
                                               object:nil];
    self.observerRegistered = YES;
}

- (void)unregisterStatusObserver {
    if (!self.observerRegistered) {
        return;
    }
    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    CFNotificationCenterRemoveObserver(center,
                                       (__bridge const void *)self,
                                       (__bridge CFStringRef)AMCFStatusUpdatedNotification,
                                       NULL);
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:UIApplicationWillEnterForegroundNotification
                                                  object:nil];
    self.observerRegistered = NO;
}

- (void)handleAppWillEnterForeground:(NSNotification *)note {
    [self requestLiveStatusFromMusic];
}

- (void)requestLiveStatusFromMusic {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)AMCFRequestStatusNotification,
                                         NULL, NULL, YES);
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        NSString *latest = AMCFReadStatusSnapshot();
        if (latest.length > 0 && ![latest isEqualToString:strongSelf.cachedSnapshot]) {
            strongSelf.cachedSnapshot = latest;
            [strongSelf updateStatusFooterAndRow];
        }
    });
}

- (void)handleStatusNotification {
    self.cachedSnapshot = AMCFReadStatusSnapshot();
    [self updateStatusFooterAndRow];
}

- (void)updateStatusFooterAndRow {
    PSSpecifier *statusGroup = [self specifierForID:@"AMCFGroupStatus"];
    PSSpecifier *statusRow = [self specifierForID:@"AMCFStatusRow"];
    if (statusGroup) {
        [statusGroup setProperty:[self statusGroupFooterText] forKey:PSFooterTextGroupKey];
        [self reloadSpecifier:statusGroup animated:NO];
    }
    if (statusRow) {
        [self reloadSpecifier:statusRow animated:NO];
    }
}

- (NSString *)statusSummaryLine {
    NSString *snapshot = self.cachedSnapshot;
    if (snapshot.length == 0) {
        return @"未检测到运行回执（请先打开 Apple Music）";
    }
    for (NSString *line in [snapshot componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        if ([line hasPrefix:@"decision="]) {
            NSString *val = [line substringFromIndex:@"decision=".length];
            if (val.length > 0) {
                return val;
            }
        }
    }
    return @"已连接 Apple Music";
}

- (NSString *)statusGroupFooterText {
    NSString *summary = [self statusSummaryLine];
    NSString *snapshot = self.cachedSnapshot;
    NSString *stateLine = nil;
    NSString *playerLine = nil;

    if (snapshot.length > 0) {
        for (NSString *line in [snapshot componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
            if ([line hasPrefix:@"state="]) {
                stateLine = line;
            } else if ([line hasPrefix:@"player="]) {
                playerLine = line;
            }
        }
    }

    NSMutableString *footer = [NSMutableString string];
    if (stateLine.length > 0) {
        [footer appendFormat:@"%@\n", stateLine];
    }
    if (playerLine.length > 0) {
        [footer appendFormat:@"%@\n", playerLine];
    }
    [footer appendFormat:@"最近判定：%@\n", summary];
#if defined(AMCF_ROOTLESS) && AMCF_ROOTLESS
    [footer appendFormat:@"Crossfade v%@ (rootless · %@)", AMCFModuleVersion, AMCFModuleBuildTimestamp()];
#else
    [footer appendFormat:@"Crossfade v%@ (roothide · %@)", AMCFModuleVersion, AMCFModuleBuildTimestamp()];
#endif
    return [footer copy];
}

- (NSString *)durationFooterForSettings:(AMCFSettingsState *)settings {
    if (settings.mode == AMCFCrossfadeModeAuto) {
        return [NSString stringWithFormat:
                @"自动模式：基准 %.1f 秒，上限 %.1f 秒（0.1 秒精度，点击右侧数值可手动输入）。点右上角蓝色「!」查看智能切歌规则。",
                settings.autoDefaultSeconds,
                settings.autoMaxSeconds];
    }
    return [NSString stringWithFormat:
            @"手动模式：固定在当前曲目结束前 %.1f 秒预先启动下一首并执行交叉渐入渐出（0.1 秒精度，点击右侧数值可手动输入）。",
            settings.manualSeconds];
}

- (NSArray *)specifiers {
    if (_specifiers) {
        return _specifiers;
    }

    NSMutableArray *all = [[self loadSpecifiersFromPlistName:@"Root" target:self] mutableCopy];
    AMCFSettingsState *settings = AMCFLoadSettingsState();
    BOOL enabled = settings.enabled;
    BOOL isAuto = (settings.mode == AMCFCrossfadeModeAuto);

    NSMutableArray *filtered = [NSMutableArray arrayWithCapacity:all.count];
    for (PSSpecifier *spec in all) {
        NSString *specID = [spec propertyForKey:PSIDKey];

        if (!enabled) {
            if ([specID isEqualToString:@"AMCFGroupMode"] ||
                [specID isEqualToString:@"AMCFModeSegment"] ||
                [specID isEqualToString:@"AMCFGroupManualDuration"] ||
                [specID isEqualToString:@"AMCFManualSeconds"] ||
                [specID isEqualToString:@"AMCFGroupAutoDuration"] ||
                [specID isEqualToString:@"AMCFAutoMaxSeconds"] ||
                [specID isEqualToString:@"AMCFAutoDefaultSeconds"] ||
                [specID isEqualToString:@"AMCFGroupAdvanced"] ||
                [specID isEqualToString:@"AMCFCurveStyle"] ||
                [specID isEqualToString:@"AMCFAtmosPolicy"] ||
                [specID isEqualToString:@"AMCFSkipSameAlbum"]) {
                continue;
            }
        } else {
            if (isAuto) {
                if ([specID isEqualToString:@"AMCFGroupManualDuration"] ||
                    [specID isEqualToString:@"AMCFManualSeconds"]) {
                    continue;
                }
            } else {
                if ([specID isEqualToString:@"AMCFGroupAutoDuration"] ||
                    [specID isEqualToString:@"AMCFAutoMaxSeconds"] ||
                    [specID isEqualToString:@"AMCFAutoDefaultSeconds"]) {
                    continue;
                }
            }
        }

        if ([specID isEqualToString:@"AMCFGroupBasic"]) {
            NSString *basicFooter = enabled
                ? @"基于 CoreMedia 原生重叠播放与 AVAudioMix 声学曲线实现，设置变更后会实时通知 Apple Music 生效。"
                : @"交叉渐入渐出已关闭，当前将按 Apple Music 默认方式播放下一首。";
            [spec setProperty:basicFooter forKey:PSFooterTextGroupKey];
        } else if ([specID isEqualToString:@"AMCFGroupAutoDuration"] ||
                   [specID isEqualToString:@"AMCFGroupManualDuration"]) {
            [spec setProperty:[self durationFooterForSettings:settings] forKey:PSFooterTextGroupKey];
        } else if ([specID isEqualToString:@"AMCFGroupStatus"]) {
            [spec setProperty:[self statusGroupFooterText] forKey:PSFooterTextGroupKey];
        }

        [filtered addObject:spec];
    }

    _specifiers = [filtered copy];
    return _specifiers;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:PSKeyNameKey];
    NSDictionary<NSString *, id> *prefs = AMCFReadPreferencesDictionary();
    id value = key.length > 0 ? prefs[key] : nil;
    if (!value) {
        value = [specifier propertyForKey:PSDefaultValueKey];
    }

    if ([key isEqualToString:AMCFKeyManualSeconds] ||
        [key isEqualToString:AMCFKeyAutoMaxSeconds] ||
        [key isEqualToString:AMCFKeyAutoDefaultSeconds]) {
        double d = [value respondsToSelector:@selector(doubleValue)] ? [value doubleValue] : 5.0;
        double minVal = [key isEqualToString:AMCFKeyAutoMaxSeconds] ? 3.0 : 1.0;
        d = AMCFClampDouble(d, minVal, 60.0);
        d = round(d * 10.0) / 10.0;
        return @(d);
    }
    return value;
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:PSKeyNameKey];
    id normalizedValue = value;

    if ([key isEqualToString:AMCFKeyManualSeconds] ||
        [key isEqualToString:AMCFKeyAutoMaxSeconds] ||
        [key isEqualToString:AMCFKeyAutoDefaultSeconds]) {
        double raw = [value respondsToSelector:@selector(doubleValue)] ? [value doubleValue] : 5.0;
        double minVal = [key isEqualToString:AMCFKeyAutoMaxSeconds] ? 3.0 : 1.0;
        double snapped = round(AMCFClampDouble(raw, minVal, 60.0) * 10.0) / 10.0;
        normalizedValue = @(snapped);
    }

    [super setPreferenceValue:normalizedValue specifier:specifier];
    if (key.length > 0) {
        AMCFWritePreferenceValue(key, normalizedValue);
    }

    // Keep autoDefaultSeconds <= autoMaxSeconds for coherent UX.
    if ([key isEqualToString:AMCFKeyAutoMaxSeconds] || [key isEqualToString:AMCFKeyAutoDefaultSeconds]) {
        AMCFSettingsState *current = AMCFLoadSettingsState();
        if (current.autoDefaultSeconds > current.autoMaxSeconds) {
            if ([key isEqualToString:AMCFKeyAutoMaxSeconds]) {
                AMCFWritePreferenceValue(AMCFKeyAutoDefaultSeconds, @(current.autoMaxSeconds));
                PSSpecifier *defaultSpec = [self specifierForID:@"AMCFAutoDefaultSeconds"];
                if (defaultSpec) {
                    [self reloadSpecifier:defaultSpec animated:NO];
                }
            } else {
                AMCFWritePreferenceValue(AMCFKeyAutoMaxSeconds, @(MAX(3.0, current.autoDefaultSeconds)));
                PSSpecifier *maxSpec = [self specifierForID:@"AMCFAutoMaxSeconds"];
                if (maxSpec) {
                    [self reloadSpecifier:maxSpec animated:NO];
                }
            }
        }
    }

    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)AMCFPrefsChangedNotification,
                                         NULL, NULL, YES);

    if ([key isEqualToString:AMCFKeyEnabled] || [key isEqualToString:AMCFKeyCrossfadeMode]) {
        [self reloadSpecifiers];
    } else if ([key isEqualToString:AMCFKeyManualSeconds] ||
               [key isEqualToString:AMCFKeyAutoMaxSeconds] ||
               [key isEqualToString:AMCFKeyAutoDefaultSeconds]) {
        AMCFSettingsState *updated = AMCFLoadSettingsState();
        NSString *groupID = (updated.mode == AMCFCrossfadeModeAuto)
            ? @"AMCFGroupAutoDuration"
            : @"AMCFGroupManualDuration";
        PSSpecifier *groupSpec = [self specifierForID:groupID];
        if (groupSpec) {
            [groupSpec setProperty:[self durationFooterForSettings:updated] forKey:PSFooterTextGroupKey];
            [self reloadSpecifier:groupSpec animated:NO];
        }
    }

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf requestLiveStatusFromMusic];
    });
}

- (NSString *)statusRowValue:(PSSpecifier *)specifier {
    return [self statusSummaryLine];
}

- (NSString *)statusRowValue {
    return [self statusRowValue:nil];
}

- (void)refreshStatus {
    [self refreshStatus:nil];
}

- (void)refreshStatus:(PSSpecifier *)specifier {
    self.cachedSnapshot = AMCFReadStatusSnapshot();
    [self updateStatusFooterAndRow];
    [self requestLiveStatusFromMusic];
}

- (void)copyDiagnosticStatus {
    [self copyDiagnosticStatus:nil];
}

- (void)copyDiagnosticStatus:(PSSpecifier *)specifier {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)AMCFRequestStatusNotification,
                                         NULL, NULL, YES);
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        NSString *snapshot = AMCFReadStatusSnapshot();
        if (snapshot.length > 0) {
            strongSelf.cachedSnapshot = snapshot;
            [strongSelf updateStatusFooterAndRow];
        } else {
            snapshot = [NSString stringWithFormat:@"Crossfade %@ (%@)\n尚无 Apple Music 运行状态快照，请先在 Apple Music 中切换或播放一首歌曲。",
                        AMCFModuleVersion, AMCFModuleBuildTimestamp()];
        }
        [UIPasteboard generalPasteboard].string = snapshot;

        if (!strongSelf.viewIfLoaded.window || strongSelf.presentedViewController) {
            return;
        }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"已复制诊断状态"
                                                                       message:snapshot
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [strongSelf presentViewController:alert animated:YES completion:nil];
    });
}

- (void)clearDiagnosticLogs {
    [self clearDiagnosticLogs:nil];
}

- (void)clearDiagnosticLogs:(PSSpecifier *)specifier {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)AMCFRequestClearLogsNotification,
                                         NULL, NULL, YES);
    self.cachedSnapshot = nil;
    [self updateStatusFooterAndRow];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf refreshStatus:nil];
    });

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"已清空诊断日志"
                                                                   message:@"已通知 Apple Music 清空日志缓冲，接下来可播放目标歌曲复现后再复制日志。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)resetDefaults {
    [self resetDefaults:nil];
}

- (void)resetDefaults:(PSSpecifier *)specifier {
    AMCFWritePreferenceValue(AMCFKeyEnabled, @YES);
    AMCFWritePreferenceValue(AMCFKeyCrossfadeMode, AMCFModeAutoValue);
    AMCFWritePreferenceValue(AMCFKeyManualSeconds, @6.0);
    AMCFWritePreferenceValue(AMCFKeyAutoMaxSeconds, @8.0);
    AMCFWritePreferenceValue(AMCFKeyAutoDefaultSeconds, @5.0);
    AMCFWritePreferenceValue(AMCFKeyCurveStyle, AMCFCurveEqualPowerValue);
    AMCFWritePreferenceValue(AMCFKeyAtmosPolicy, AMCFAtmosSkipMismatchValue);
    AMCFWritePreferenceValue(AMCFKeySkipSameAlbumSequential, @YES);
    AMCFWritePreferenceValue(AMCFKeyDebugLogging, @NO);

    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)AMCFPrefsChangedNotification,
                                         NULL, NULL, YES);
    [self reloadSpecifiers];
    [self requestLiveStatusFromMusic];
}

@end

static void AMCFPrefStatusUpdatedCallback(CFNotificationCenterRef center,
                                          void *observer,
                                          CFStringRef name,
                                          const void *object,
                                          CFDictionaryRef userInfo) {
    AMCrossfadeRootController *controller = (__bridge AMCrossfadeRootController *)observer;
    if (!controller) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [controller handleStatusNotification];
    });
}
