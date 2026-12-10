//
//  ASCore.m
//  AdSkipper
//

#import "ASCore.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>

static NSString *const kPrefDomain = @"com.yg.adskipper";
static NSString *const kJBPrefPath = @"/var/mobile/Library/Preferences/com.yg.adskipper.plist";

#pragma mark - 日志

// 注意：ASLog 不能访问 [ASConfig shared]——reload 内部会调用 ASLog，
// 而 reload 由 shared 的 dispatch_once 触发，会造成 dispatch_once 重入死锁。
// 日志开关用独立原子标志。
static volatile int32_t gLogEnabled = 1;

void ASSetLogEnabled(BOOL enabled) {
    gLogEnabled = enabled ? 1 : 0;
}

void ASLog(NSString *fmt, ...) {
    if (!gLogEnabled) return;
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[AdSkipper] %@", msg);
}

#pragma mark - 配置

@implementation ASConfig

+ (instancetype)shared {
    static ASConfig *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        inst = [ASConfig new];
        [inst reload];
    });
    return inst;
}

- (instancetype)init {
    if ((self = [super init])) {
        _enableAdSkip      = YES;
        _enableGyroShield  = YES;
        _hardBlockSensors  = NO;
        _blockStoreJump    = YES;
        _aggressiveDismiss = NO;
        _verboseLog        = YES;
        _enableSDKHook     = YES;
        _sdkHookDryRun     = NO;
        _gyroThreshold     = 0.22;
        _firstDelay        = 0.7;
        _scanRounds        = 4;
        _scanInterval      = 0.45;
        _scanThrottle      = 0.5;
    }
    return self;
}

/// 依次尝试：越狱全局域 → App 沙箱 Preferences → App 沙箱 Documents → 内置默认
///
/// 沙箱 Documents 这一档是给 LiveContainer / 免越狱场景准备的：
/// 每个 App 有自己的 Documents，把 AdSkipperConfig.plist 丢进去就能单独调参，
/// 不用重签 IPA。
- (NSDictionary *)loadDict {
    NSFileManager *fm = [NSFileManager defaultManager];

    if ([fm fileExistsAtPath:kJBPrefPath]) {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kJBPrefPath];
        if (d) return d;
    }

    NSString *sandbox = [NSHomeDirectory() stringByAppendingPathComponent:
                         @"Library/Preferences/com.yg.adskipper.plist"];
    if ([fm fileExistsAtPath:sandbox]) {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:sandbox];
        if (d) return d;
    }

    NSString *docCfg = [NSHomeDirectory() stringByAppendingPathComponent:
                        @"Documents/AdSkipperConfig.plist"];
    if ([fm fileExistsAtPath:docCfg]) {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:docCfg];
        if (d) return d;
    }

    // 打包时塞进 App 内的兜底配置
    NSString *bundleCfg = [[NSBundle mainBundle] pathForResource:@"AdSkipperConfig" ofType:@"plist"];
    if (bundleCfg) {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:bundleCfg];
        if (d) return d;
    }

    return @{};
}

- (void)reload {
    NSDictionary *d = [self loadDict];

    self.enableAdSkip      = d[@"EnableAdSkip"]      ? [d[@"EnableAdSkip"] boolValue]      : self.enableAdSkip;
    self.enableGyroShield  = d[@"EnableGyroShield"]  ? [d[@"EnableGyroShield"] boolValue]  : self.enableGyroShield;
    self.hardBlockSensors  = d[@"HardBlockSensors"]  ? [d[@"HardBlockSensors"] boolValue]  : self.hardBlockSensors;
    self.blockStoreJump    = d[@"BlockStoreJump"]    ? [d[@"BlockStoreJump"] boolValue]    : self.blockStoreJump;
    self.aggressiveDismiss = d[@"AggressiveDismiss"] ? [d[@"AggressiveDismiss"] boolValue] : self.aggressiveDismiss;
    self.verboseLog        = d[@"VerboseLog"]        ? [d[@"VerboseLog"] boolValue]        : self.verboseLog;
    self.enableSDKHook     = d[@"EnableSDKHook"]     ? [d[@"EnableSDKHook"] boolValue]     : self.enableSDKHook;
    self.sdkHookDryRun     = d[@"SDKHookDryRun"]     ? [d[@"SDKHookDryRun"] boolValue]     : self.sdkHookDryRun;

    if (d[@"GyroThreshold"]) self.gyroThreshold = [d[@"GyroThreshold"] doubleValue];
    if (d[@"FirstDelay"])    self.firstDelay    = [d[@"FirstDelay"] doubleValue];
    if (d[@"ScanRounds"])    self.scanRounds    = [d[@"ScanRounds"] intValue];
    if (d[@"ScanInterval"])  self.scanInterval  = [d[@"ScanInterval"] doubleValue];
    if (d[@"ScanThrottle"])  self.scanThrottle  = [d[@"ScanThrottle"] doubleValue];

    // 越界保护
    if (self.scanRounds < 1)   self.scanRounds = 1;
    if (self.scanRounds > 30)  self.scanRounds = 30;
    if (self.scanInterval < 0.05) self.scanInterval = 0.05;
    if (self.gyroThreshold < 0.02) self.gyroThreshold = 0.02;

    ASSetLogEnabled(self.verboseLog);
    ASLog(@"config: skip=%d gyro=%d hard=%d store=%d aggressive=%d thr=%.2f",
          (int)self.enableAdSkip, (int)self.enableGyroShield, (int)self.hardBlockSensors,
          (int)self.blockStoreJump, (int)self.aggressiveDismiss, self.gyroThreshold);
}

@end

#pragma mark - URL 判定

BOOL ASIsStoreURL(NSURL *_Nullable url) {
    if (!url) return NO;
    NSString *scheme = url.scheme.lowercaseString;
    if (!scheme) return NO;

    if ([scheme hasPrefix:@"itms-apps"]) return YES;
    if ([scheme isEqualToString:@"itms-services"]) return YES;

    NSString *host = url.host.lowercaseString ?: @"";
    if (([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"]) &&
        ([host containsString:@"apps.apple.com"] || [host containsString:@"itunes.apple.com"])) {
        return YES;
    }
    return NO;
}

BOOL ASIsSplashLikeClass(Class cls) {
    if (!cls) return NO;
    NSString *cn = NSStringFromClass(cls);
    if (!cn.length) return NO;

    static NSArray<NSString *> *needles;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        needles = @[ @"Splash", @"splash", @"SplashAd", @"Interstitial",
                     @"AdViewController", @"OpenScreen", @"StartupAd" ];
    });
    for (NSString *n in needles) {
        if ([cn containsString:n]) return YES;
    }
    return NO;
}

#pragma mark - 跳过按钮搜索

static NSArray<NSString *> *ASKeywordList(void) {
    static NSArray *k;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        k = @[ @"跳过", @"跳 过", @"跳过广告", @"关闭广告", @"关闭此广告",
               @"关闭", @"Skip", @"skip", @"SKIP", @"Skip Ad", @"Dismiss" ];
    });
    return k;
}

static BOOL ASTextMatchesSkip(NSString *t) {
    if (!t || t.length == 0) return NO;
    for (NSString *k in ASKeywordList()) {
        if ([t containsString:k]) return YES;
    }
    return NO;
}

static UIWindow *ASKeyWindow(void) {
    UIWindow *key = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.isKeyWindow) { key = w; break; }
    }
    if (!key) key = UIApplication.sharedApplication.windows.firstObject;
    return key;
}

/// 从 label 向上找最近的可点击祖先
static UIView *ASClickableAncestor(UIView *v) {
    UIView *p = v;
    int guard = 0;
    while (p && guard++ < 8) {
        if ([p isKindOfClass:[UIControl class]]) return p;
        if (p.gestureRecognizers.count > 0) return p;
        p = p.superview;
    }
    return nil;
}

static UIView *ASSearchTree(UIView *v, CGFloat sw, CGFloat sh, int depth) {
    if (!v || depth > 48) return nil;
    if (v.hidden || v.alpha < 0.05) return nil;
    if (![v isUserInteractionEnabled]) return nil;

    // 1) UIControl（UIButton / UISlider 之类）
    if ([v isKindOfClass:[UIControl class]]) {
        CGRect f = [v convertRect:v.bounds toView:v.window];
        BOOL topArea   = f.origin.y < sh * 0.30;
        BOOL rightSide = (f.origin.x + f.size.width) > sw * 0.55;
        BOOL small     = f.size.width > 8 && f.size.height > 8 &&
                         f.size.width <= sw * 0.55 && f.size.height <= 130;
        if (topArea && rightSide && small) {
            NSString *t = nil;
            if ([v isKindOfClass:[UIButton class]]) {
                UIButton *b = (UIButton *)v;
                t = [b titleForState:UIControlStateNormal] ?: [b titleForState:UIControlStateHighlighted];
            }
            if (!t.length) t = v.accessibilityLabel;
            if (!t.length && [v isKindOfClass:[UILabel class]]) t = ((UILabel *)v).text;
            if (ASTextMatchesSkip(t)) return v;
        }
    }

    // 2) UILabel 文本命中 → 向上找可点击祖先
    if ([v isKindOfClass:[UILabel class]]) {
        UILabel *lb = (UILabel *)v;
        if (ASTextMatchesSkip(lb.text) || ASTextMatchesSkip(lb.accessibilityLabel)) {
            CGRect f = [lb convertRect:lb.bounds toView:lb.window];
            if (f.origin.y < sh * 0.30 && (f.origin.x + f.size.width) > sw * 0.55) {
                UIView *clickable = ASClickableAncestor(lb);
                if (clickable) return clickable;
            }
        }
    }

    // 3) 深度优先
    for (UIView *sub in v.subviews) {
        UIView *r = ASSearchTree(sub, sw, sh, depth + 1);
        if (r) return r;
    }
    return nil;
}

static UIView *ASFindSkipControl(UIWindow *win) {
    if (!win) return nil;
    CGSize screen = win.bounds.size;
    if (screen.width <= 0 || screen.height <= 0) {
        screen = UIScreen.mainScreen.bounds.size;
    }
    return ASSearchTree(win, screen.width, screen.height, 0);
}

/// 在 presentedVC 链里找开屏广告 VC
static UIViewController *ASFindSplashVC(UIViewController *root, int depth) {
    if (!root || depth > 10) return nil;
    if (ASIsSplashLikeClass(root.class)) return root;
    if (root.presentedViewController) {
        UIViewController *r = ASFindSplashVC(root.presentedViewController, depth + 1);
        if (r) return r;
    }
    return nil;
}

#pragma mark - 点击 / 跳过

static void ASTapView(UIView *v) {
    if (!v || !v.window) return;

    if ([v isKindOfClass:[UIControl class]]) {
        UIControl *c = (UIControl *)v;
        [c sendActionsForControlEvents:UIControlEventTouchUpInside];
        ASLog(@"tapped UIControl %@", NSStringFromClass(v.class));
        return;
    }

    // 手势型按钮：命中点合成一次点按
    if (v.gestureRecognizers.count > 0) {
        CGPoint pt = [v convertPoint:CGPointMake(CGRectGetMidX(v.bounds), CGRectGetMidY(v.bounds))
                              toView:v.window];
        UIView *hit = [v.window hitTest:pt withEvent:nil];
        if (hit && [hit isKindOfClass:[UIControl class]]) {
            [(UIControl *)hit sendActionsForControlEvents:UIControlEventTouchUpInside];
            ASLog(@"hitTest tapped %@", NSStringFromClass(hit.class));
        } else {
            ASLog(@"gesture-only view, cannot synthesize touch reliably: %@", NSStringFromClass(v.class));
        }
    }
}

static CFAbsoluteTime gLastScan = 0;

static void ASDoOneScan(void) {
    ASConfig *c = [ASConfig shared];
    if (!c.enableAdSkip) return;

    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - gLastScan < c.scanThrottle) return;
    gLastScan = now;

    UIWindow *win = ASKeyWindow();
    if (!win) return;

    UIView *btn = ASFindSkipControl(win);
    if (btn) {
        ASTapView(btn);
        return;
    }

    if (c.aggressiveDismiss) {
        UIViewController *splash = ASFindSplashVC(win.rootViewController, 0);
        if (splash && splash.presentingViewController) {
            ASLog(@"aggressive dismiss splash VC: %@", NSStringFromClass(splash.class));
            [splash dismissViewControllerAnimated:NO completion:nil];
        }
    }
}

void ASScanAndSkip(double extraDelay) {
    ASConfig *c = [ASConfig shared];
    if (!c.enableAdSkip) return;

    double base = c.firstDelay + extraDelay;
    int rounds = c.scanRounds;
    double iv = c.scanInterval;

    for (int i = 0; i < rounds; i++) {
        double delay = base + i * iv;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            ASDoOneScan();
        });
    }
}

#pragma mark - 前台看门狗

static void ASWatchdogTick(int remaining) {
    if (remaining <= 0) return;
    ASDoOneScan();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        ASWatchdogTick(remaining - 1);
    });
}

void ASStartWatchdog(NSTimeInterval seconds) {
    if (![ASConfig shared].enableAdSkip) return;
    int rounds = (int)MAX(1.0, seconds);
    if (rounds > 120) rounds = 120;
    ASLog(@"watchdog start: %d s", rounds);
    ASWatchdogTick(rounds);
}

#pragma mark - 传感器 handler 包装

static inline BOOL ASAccelerationIsShake(CMAcceleration a, double threshold) {
    double mag = sqrt(a.x * a.x + a.y * a.y + a.z * a.z);
    return fabs(mag - 1.0) > threshold;
}

CMAccelerometerHandler ASWrapAccelerometerHandler(CMAccelerometerHandler _Nullable handler) {
    if (!handler) return handler;
    if (![ASConfig shared].enableGyroShield) return handler;

    CMAccelerometerHandler original = [handler copy];
    double threshold = [ASConfig shared].gyroThreshold;

    return ^(CMAccelerometerData * _Nullable data, NSError * _Nullable error) {
        if (!data) { original(data, error); return; }
        if (ASAccelerationIsShake(data.acceleration, threshold)) {
            return; // 丢弃摇动样本：SDK 永远等不到"摇一摇"触发
        }
        original(data, error);
    };
}

CMGyroHandler ASWrapGyroHandler(CMGyroHandler _Nullable handler) {
    if (!handler) return handler;
    if (![ASConfig shared].enableGyroShield) return handler;

    CMGyroHandler original = [handler copy];
    return ^(CMGyroData * _Nullable data, NSError * _Nullable error) {
        if (!data) { original(data, error); return; }
        // 陀螺仪数据同样一律压平：旋转速率归零
        CMGyroData *flat = data;
        // CMGyroData.rotationRate 是只读结构体，直接用原始指针覆写
        Ivar iv = class_getInstanceVariable([CMGyroData class], "_rotationRate");
        if (iv) {
            ptrdiff_t off = ivar_getOffset(iv);
            CMRotationRate zero = {0, 0, 0};
            uint8_t *base = (uint8_t *)(__bridge void *)flat;
            memcpy(base + off, &zero, sizeof(zero));
        }
        original(flat, error);
    };
}

CMDeviceMotionHandler ASWrapMotionHandler(CMDeviceMotionHandler _Nullable handler) {
    if (!handler) return handler;
    if (![ASConfig shared].enableGyroShield) return handler;

    CMDeviceMotionHandler original = [handler copy];
    double threshold = [ASConfig shared].gyroThreshold;

    return ^(CMDeviceMotion * _Nullable motion, NSError * _Nullable error) {
        if (!motion) { original(motion, error); return; }
        CMAcceleration ua = motion.userAcceleration;
        double uaMag = sqrt(ua.x * ua.x + ua.y * ua.y + ua.z * ua.z);
        if (uaMag > threshold) {
            return; // 用户加速度过大 → 判定为摇动 → 丢弃
        }
        original(motion, error);
    };
}
