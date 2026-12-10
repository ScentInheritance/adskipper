//
//  ASAdSDK.m
//  第三方广告 SDK 通用拦截层。
//
//  思路：国内开屏广告 90% 来自穿山甲(CSJ/Pangle)、优量汇(GDT)、百青藤(Baidu)、
//  Mintegral、快手(KSAd)。这些 SDK 的「展示」入口方法名高度规律：
//      -[XXXSplashAd showSplashViewInRootViewController:]
//      -[XXXInterstitialAd showInterstitialAdFromRootViewController:]
//      +[XXXSplashAd showSplashAd]
//  共同点：返回类型都是 void，选择器都以 show 开头（或含 AndShow）。
//
//  所以我们不做「按类名硬编码」的 hook，而是在运行期扫一遍已加载的类：
//  凡是类名带 SDK 特征词、且方法满足「返回 void + show*」的，一律替换成空实现。
//  好处：腾讯视频、外卖霸王餐这种不告诉你用哪个 SDK 的 App，不用反汇编也能盖住。
//  坏处：极少数非广告类（比如游戏启动画面叫 SplashViewController）会被误伤，
//        所以提供了 sdkHookDryRun 干跑模式——只打日志不拦截，用来先确认命中面。
//

#import "ASCore.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <string.h>

static NSMutableDictionary<NSString *, NSValue *> *gOrigIMPs = nil;
static NSMutableSet<NSString *> *gSweptClasses = nil;

// 类名特征词。注意用子串匹配，不用前缀匹配——SDK 的类名千奇百怪，
// 比如 tencent 自家的广告控件就叫 TADSplashView。
static const char *kClassTokens[] = {
    "CSJ", "BUAd", "BUNative", "BUInterstitial", "BUSplash",   // 穿山甲（国内）
    "Pangle", "TTAd", "TTSplash",                              // 穿山甲（海外 / TikTok）
    "GDT", "GDTSDK",                                           // 优量汇（腾讯广告联盟）
    "BaiduMob", "BaiduMobAd",                                  // 百青藤
    "Mintegral", "MTG",                                        // Mintegral
    "KSAd", "KSInterstitial", "KSNative",                      // 快手
    "Sigmob", "OneWay", "Inmobi", "AdMob", "IronSource",       // 其它常见联盟
    "SplashView", "SplashAd", "InterstitialAd",                // 通用命名
    NULL
};

// 这些是 UIKit / Foundation / 系统框架里的类，绝对不能碰。
static BOOL ASIsSystemClass(const char *name) {
    if (!name || !name[0]) return YES;
    if (strncmp(name, "NS", 2) == 0) return YES;
    if (strncmp(name, "UI", 2) == 0) return YES;
    if (strncmp(name, "CA", 2) == 0) return YES;
    if (strncmp(name, "SK", 2) == 0) return YES;
    if (strncmp(name, "__", 2) == 0) return YES;
    if (strncmp(name, "_", 1) == 0) return YES;
    return NO;
}

static BOOL ASClassLooksLikeAdSDK(const char *name) {
    if (ASIsSystemClass(name)) return NO;
    for (int i = 0; kClassTokens[i]; i++) {
        if (strstr(name, kClassTokens[i])) return YES;
    }
    return NO;
}

// 选择器像「展示广告」：show / showXxx / loadAdAndShow / presentSplash ...
static BOOL ASSelectorLooksLikeShow(const char *sel) {
    if (!sel || !sel[0]) return NO;
    if (strncmp(sel, "show", 4) == 0) return YES;
    if (strstr(sel, "AndShow") != NULL) return YES;
    if (strstr(sel, "showSplash") != NULL) return YES;
    if (strstr(sel, "SplashAd") != NULL && strstr(sel, "show") != NULL) return YES;
    if (strstr(sel, "Interstitial") != NULL && strstr(sel, "show") != NULL) return YES;
    return NO;
}

static void AS_noopShow(id self, SEL _cmd) {
    ASConfig *c = [ASConfig shared];

    if (!c.enableSDKHook || c.sdkHookDryRun) {
        NSString *key = [NSString stringWithFormat:@"%s|%s",
                         class_getName(object_getClass(self)), sel_getName(_cmd)];
        NSValue *v = gOrigIMPs[key];
        if (c.sdkHookDryRun) {
            ASLog(@"[dryrun] SDK show hit: -[%@ %@]", NSStringFromClass(object_getClass(self)),
                  NSStringFromSelector(_cmd));
        }
        if (v) {
            IMP imp = [v pointerValue];
            ((void (*)(id, SEL))imp)(self, _cmd);
        }
        return;
    }

    ASLog(@"SDK show swallowed: -[%@ %@]", NSStringFromClass(object_getClass(self)),
          NSStringFromSelector(_cmd));
}

static void ASSweepMethods(Class cls, BOOL classMethods) {
    if (!cls) return;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    if (!methods) return;

    for (unsigned int i = 0; i < count; i++) {
        Method m = methods[i];
        const char *types = method_getTypeEncoding(m);
        // 只碰返回 void 的：返回 BOOL/id 的方法被 void 实现顶替会导致寄存器脏值。
        if (!types || types[0] != 'v') continue;

        SEL sel = method_getName(m);
        const char *name = sel_getName(sel);
        if (!ASSelectorLooksLikeShow(name)) continue;

        NSString *key = [NSString stringWithFormat:@"%s|%s", class_getName(cls), name];
        if (gOrigIMPs[key]) continue;                 // 已经换过

        IMP orig = method_getImplementation(m);
        gOrigIMPs[key] = [NSValue valueWithPointer:orig];

        if (classMethods) {
            // 类方法：替换在元类上，调用时 self 是类对象本身
            class_replaceMethod(object_getClass((id)cls), sel, (IMP)AS_noopShow, types);
        } else {
            class_replaceMethod(cls, sel, (IMP)AS_noopShow, types);
        }
        ASLog(@"sdk hook: %c[%@ %s]", classMethods ? '+' : '-', NSStringFromClass(cls), name);
    }
    free(methods);
}

// 可重入：冷启动扫一次，之后 watchdog 再调几次，把「按需 dlopen 的 SDK」也扫进来。
void ASInstallSDKHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gOrigIMPs = [NSMutableDictionary new];
        gSweptClasses = [NSMutableSet new];
    });

    int total = objc_getClassList(NULL, 0);
    if (total <= 0) return;

    Class *classes = (Class *)malloc(sizeof(Class) * (size_t)total);
    if (!classes) return;
    total = objc_getClassList(classes, total);

    int touched = 0;
    for (int i = 0; i < total; i++) {
        Class cls = classes[i];
        if (!cls) continue;
        const char *cname = class_getName(cls);
        if (!ASClassLooksLikeAdSDK(cname)) continue;

        NSString *clsKey = [NSString stringWithUTF8String:cname];
        if ([gSweptClasses containsObject:clsKey]) continue;
        [gSweptClasses addObject:clsKey];

        ASSweepMethods(cls, NO);

        Class meta = object_getClass((id)cls);
        if (meta && meta != cls) ASSweepMethods(meta, YES);

        touched++;
    }
    free(classes);

    ASLog(@"SDK sweep done: %d sdk classes, %lu methods replaced",
          touched, (unsigned long)gOrigIMPs.count);
}
