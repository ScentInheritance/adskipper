//
//  ASHooks.m
//  零依赖 hook 层：纯 Objective-C runtime（class_replaceMethod），
//  不依赖 Substrate / ElleKit，越狱 deb 和免越狱 dylib 注入跑同一份二进制。
//

#import "ASCore.h"
#import <CoreMotion/CoreMotion.h>
#import <StoreKit/StoreKit.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#pragma mark - hook 工具

static IMP ASReplace(Class cls, SEL sel, IMP replacement) {
    if (!cls) return NULL;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) {
        ASLog(@"hook miss: -[%@ %@]", NSStringFromClass(cls), NSStringFromSelector(sel));
        return NULL;
    }
    const char *types = method_getTypeEncoding(m);
    IMP old = method_getImplementation(m);
    class_replaceMethod(cls, sel, replacement, types);
    return old;
}

#pragma mark - 原始 IMP 表

static void (*orig_makeKeyAndVisible)(id, SEL);
static void (*orig_viewDidAppear)(id, SEL, BOOL);
static void (*orig_presentVC)(id, SEL, id, BOOL, id);

static BOOL (*orig_isAccelAvailable)(id, SEL);
static BOOL (*orig_isGyroAvailable)(id, SEL);
static BOOL (*orig_isDeviceMotionAvailable)(id, SEL);
static BOOL (*orig_isMagnetometerAvailable)(id, SEL);

static void (*orig_startAccel)(id, SEL, id, id);
static void (*orig_startGyro)(id, SEL, id, id);
static void (*orig_startMotion)(id, SEL, id, id);
static void (*orig_startMotionFrame)(id, SEL, NSUInteger, id, id);
static void (*orig_startAccelPolling)(id, SEL);
static void (*orig_startMotionPolling)(id, SEL);

static void (*orig_motionEnded)(id, SEL, NSInteger, id);
static void (*orig_motionBegan)(id, SEL, NSInteger, id);

static BOOL (*orig_openURL)(id, SEL, id);
static void (*orig_openURLOptions)(id, SEL, id, id, id);
static void (*orig_loadProduct)(id, SEL, id, id);
static void (*orig_storeViewDidAppear)(id, SEL, BOOL);
static BOOL (*orig_openApplicationWithBundleID)(id, SEL, id);

#pragma mark - ========== 一、开屏广告自动跳过 ==========

static void AS_makeKeyAndVisible(id self, SEL _cmd) {
    if (orig_makeKeyAndVisible) orig_makeKeyAndVisible(self, _cmd);
    if ([ASConfig shared].enableAdSkip) {
        ASLog(@"window makeKeyAndVisible -> schedule scan");
        ASScanAndSkip(0.0);
    }
}

static void AS_viewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_viewDidAppear) orig_viewDidAppear(self, _cmd, animated);
    if (![ASConfig shared].enableAdSkip) return;

    Class cls = object_getClass(self);
    if (ASIsSplashLikeClass(cls)) {
        ASLog(@"splash-like VC appeared: %@", NSStringFromClass(cls));
        ASScanAndSkip(0.0);
    } else if ([self presentingViewController] != nil) {
        ASScanAndSkip(0.3);
    }
}

static void AS_presentViewController(id self, SEL _cmd, id vc, BOOL animated, id completion) {
    if (orig_presentVC) orig_presentVC(self, _cmd, vc, animated, completion);
    if (![ASConfig shared].enableAdSkip) return;
    if (vc && ASIsSplashLikeClass(object_getClass(vc))) {
        ASLog(@"presenting splash VC: %@", NSStringFromClass(object_getClass(vc)));
        ASScanAndSkip(0.0);
    }
}

#pragma mark - ========== 二、摇一摇广告：陀螺仪/加速度屏蔽 ==========

static BOOL AS_isAccelAvailable(id self, SEL _cmd) {
    if ([ASConfig shared].enableGyroShield && [ASConfig shared].hardBlockSensors) {
        ASLog(@"isAccelerometerAvailable -> NO (fake)");
        return NO;
    }
    return orig_isAccelAvailable ? orig_isAccelAvailable(self, _cmd) : YES;
}

static BOOL AS_isGyroAvailable(id self, SEL _cmd) {
    if ([ASConfig shared].enableGyroShield && [ASConfig shared].hardBlockSensors) return NO;
    return orig_isGyroAvailable ? orig_isGyroAvailable(self, _cmd) : YES;
}

static BOOL AS_isDeviceMotionAvailable(id self, SEL _cmd) {
    if ([ASConfig shared].enableGyroShield && [ASConfig shared].hardBlockSensors) return NO;
    return orig_isDeviceMotionAvailable ? orig_isDeviceMotionAvailable(self, _cmd) : YES;
}

static BOOL AS_isMagnetometerAvailable(id self, SEL _cmd) {
    if ([ASConfig shared].enableGyroShield && [ASConfig shared].hardBlockSensors) return NO;
    return orig_isMagnetometerAvailable ? orig_isMagnetometerAvailable(self, _cmd) : YES;
}

static void AS_startAccelerometerUpdatesToQueue(id self, SEL _cmd, id queue, id handler) {
    ASLog(@"startAccelerometerUpdatesToQueue");
    id wrapped = ASWrapAccelerometerHandler((CMAccelerometerHandler)handler);
    if (orig_startAccel) orig_startAccel(self, _cmd, queue, wrapped);
}

static void AS_startGyroUpdatesToQueue(id self, SEL _cmd, id queue, id handler) {
    ASLog(@"startGyroUpdatesToQueue");
    id wrapped = ASWrapGyroHandler((CMGyroHandler)handler);
    if (orig_startGyro) orig_startGyro(self, _cmd, queue, wrapped);
}

static void AS_startDeviceMotionUpdatesToQueue(id self, SEL _cmd, id queue, id handler) {
    ASLog(@"startDeviceMotionUpdatesToQueue");
    id wrapped = ASWrapMotionHandler((CMDeviceMotionHandler)handler);
    if (orig_startMotion) orig_startMotion(self, _cmd, queue, wrapped);
}

static void AS_startDeviceMotionUpdatesUsingReferenceFrame(id self, SEL _cmd,
                                                          NSUInteger frame, id queue, id handler) {
    ASLog(@"startDeviceMotionUpdatesUsingReferenceFrame");
    id wrapped = ASWrapMotionHandler((CMDeviceMotionHandler)handler);
    if (orig_startMotionFrame) orig_startMotionFrame(self, _cmd, frame, queue, wrapped);
}

static void AS_startAccelerometerUpdates(id self, SEL _cmd) {
    if ([ASConfig shared].enableGyroShield && [ASConfig shared].hardBlockSensors) {
        ASLog(@"startAccelerometerUpdates -> blocked");
        return;
    }
    if (orig_startAccelPolling) orig_startAccelPolling(self, _cmd);
}

static void AS_startDeviceMotionUpdates(id self, SEL _cmd) {
    if ([ASConfig shared].enableGyroShield && [ASConfig shared].hardBlockSensors) {
        ASLog(@"startDeviceMotionUpdates -> blocked");
        return;
    }
    if (orig_startMotionPolling) orig_startMotionPolling(self, _cmd);
}

static void AS_motionEnded(id self, SEL _cmd, NSInteger motion, id event) {
    if ([ASConfig shared].enableGyroShield && motion == UIEventSubtypeMotionShake) {
        ASLog(@"motionEnded: shake -> swallowed");
        return;
    }
    if (orig_motionEnded) orig_motionEnded(self, _cmd, motion, event);
}

static void AS_motionBegan(id self, SEL _cmd, NSInteger motion, id event) {
    if ([ASConfig shared].enableGyroShield && motion == UIEventSubtypeMotionShake) return;
    if (orig_motionBegan) orig_motionBegan(self, _cmd, motion, event);
}

#pragma mark - ========== 三、App Store 跳转拦截 ==========

static BOOL AS_openURL(id self, SEL _cmd, NSURL *url) {
    if ([ASConfig shared].blockStoreJump && ASIsStoreURL(url)) {
        ASLog(@"blocked openURL: %@", url.absoluteString);
        return YES;
    }
    return orig_openURL ? orig_openURL(self, _cmd, url) : NO;
}

static void AS_openURLOptions(id self, SEL _cmd, NSURL *url, id options, id completion) {
    if ([ASConfig shared].blockStoreJump && ASIsStoreURL(url)) {
        ASLog(@"blocked openURL(options): %@", url.absoluteString);
        if (completion) ((void (^)(BOOL))completion)(YES);
        return;
    }
    if (orig_openURLOptions) orig_openURLOptions(self, _cmd, url, options, completion);
}

static void AS_loadProductWithParameters(id self, SEL _cmd, id parameters, id block) {
    if ([ASConfig shared].blockStoreJump) {
        ASLog(@"blocked SKStoreProductViewController load");
        if (block) ((void (^)(BOOL, id))block)(NO, nil);
        return;
    }
    if (orig_loadProduct) orig_loadProduct(self, _cmd, parameters, block);
}

static void AS_storeViewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_storeViewDidAppear) orig_storeViewDidAppear(self, _cmd, animated);
    if ([ASConfig shared].blockStoreJump) {
        ASLog(@"SKStoreProductViewController appeared -> dismiss");
        [(UIViewController *)self dismissViewControllerAnimated:NO completion:nil];
    }
}

static BOOL AS_openApplicationWithBundleID(id self, SEL _cmd, NSString *bundleID) {
    if ([ASConfig shared].blockStoreJump && [bundleID isEqualToString:@"com.apple.AppStore"]) {
        ASLog(@"blocked LSApplicationWorkspace open: %@", bundleID);
        return YES;
    }
    return orig_openApplicationWithBundleID ? orig_openApplicationWithBundleID(self, _cmd, bundleID) : NO;
}

#pragma mark - ========== 四、安装 ==========

__attribute__((constructor))
static void ASInstallHooks(void) {
    [[ASConfig shared] reload];
    ASLog(@"AdSkipper hooks installing...");

    // --- 开屏广告 ---
    orig_makeKeyAndVisible = ASReplace(objc_getClass("UIWindow"),
                                       @selector(makeKeyAndVisible),
                                       (IMP)AS_makeKeyAndVisible);
    orig_viewDidAppear = ASReplace(objc_getClass("UIViewController"),
                                   @selector(viewDidAppear:),
                                   (IMP)AS_viewDidAppear);
    orig_presentVC = ASReplace(objc_getClass("UIViewController"),
                               @selector(presentViewController:animated:completion:),
                               (IMP)AS_presentViewController);

    // --- 摇一摇 ---
    Class cm = objc_getClass("CMMotionManager");
    orig_isAccelAvailable        = ASReplace(cm, @selector(isAccelerometerAvailable), (IMP)AS_isAccelAvailable);
    orig_isGyroAvailable         = ASReplace(cm, @selector(isGyroAvailable),          (IMP)AS_isGyroAvailable);
    orig_isDeviceMotionAvailable = ASReplace(cm, @selector(isDeviceMotionAvailable),  (IMP)AS_isDeviceMotionAvailable);
    orig_isMagnetometerAvailable = ASReplace(cm, @selector(isMagnetometerAvailable),  (IMP)AS_isMagnetometerAvailable);

    orig_startAccel        = ASReplace(cm, @selector(startAccelerometerUpdatesToQueue:withHandler:), (IMP)AS_startAccelerometerUpdatesToQueue);
    orig_startGyro         = ASReplace(cm, @selector(startGyroUpdatesToQueue:withHandler:),          (IMP)AS_startGyroUpdatesToQueue);
    orig_startMotion       = ASReplace(cm, @selector(startDeviceMotionUpdatesToQueue:withHandler:),  (IMP)AS_startDeviceMotionUpdatesToQueue);
    orig_startMotionFrame  = ASReplace(cm, @selector(startDeviceMotionUpdatesUsingReferenceFrame:toQueue:withHandler:), (IMP)AS_startDeviceMotionUpdatesUsingReferenceFrame);
    orig_startAccelPolling = ASReplace(cm, @selector(startAccelerometerUpdates), (IMP)AS_startAccelerometerUpdates);
    orig_startMotionPolling= ASReplace(cm, @selector(startDeviceMotionUpdates),  (IMP)AS_startDeviceMotionUpdates);

    orig_motionEnded = ASReplace(objc_getClass("UIWindow"), @selector(motionEnded:withEvent:), (IMP)AS_motionEnded);
    orig_motionBegan = ASReplace(objc_getClass("UIResponder"), @selector(motionBegan:withEvent:), (IMP)AS_motionBegan);

    // --- 商店跳转 ---
    Class app = objc_getClass("UIApplication");
    orig_openURL        = ASReplace(app, @selector(openURL:), (IMP)AS_openURL);
    orig_openURLOptions = ASReplace(app, @selector(openURL:options:completionHandler:), (IMP)AS_openURLOptions);

    Class sk = objc_getClass("SKStoreProductViewController");
    if (sk) {
        orig_loadProduct        = ASReplace(sk, @selector(loadProductWithParameters:completionBlock:), (IMP)AS_loadProductWithParameters);
        orig_storeViewDidAppear = ASReplace(sk, @selector(viewDidAppear:), (IMP)AS_storeViewDidAppear);
    }

    Class lsaw = objc_getClass("LSApplicationWorkspace");
    if (lsaw) {
        orig_openApplicationWithBundleID = ASReplace(lsaw, @selector(openApplicationWithBundleID:), (IMP)AS_openApplicationWithBundleID);
    }

    // 看门狗：不依赖任何 hook 时机。冷启动后先扫 20 秒；
    // 之后每次回前台再扫 6 秒，覆盖「切后台 → 回前台又弹广告」。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        ASStartWatchdog(20);
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            ASStartWatchdog(6);
            ASInstallSDKHooks();   // 回前台时补扫一次，覆盖按需 dlopen 的广告 SDK
        }];
    });

    // 广告 SDK 通常不是启动那一刻就加载的（很多走动态 framework），
    // 所以错开几个时间点反复扫，每次只处理新出现的类。
    ASInstallSDKHooks();
    for (int i = 1; i <= 6; i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 0.8 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            ASInstallSDKHooks();
        });
    }

    ASLog(@"AdSkipper hooks installed");
}
