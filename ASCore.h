//
//  ASCore.h
//  AdSkipper — 开屏广告自动跳过 + 摇一摇(陀螺仪)广告屏蔽
//  Target: iOS 14.0 ~ 17.x (device: iOS 17.3.1)
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreMotion/CoreMotion.h>

NS_ASSUME_NONNULL_BEGIN

#pragma mark - 配置

@interface ASConfig : NSObject

@property (nonatomic, assign) BOOL enableAdSkip;        // 自动点掉开屏广告的「跳过」
@property (nonatomic, assign) BOOL enableGyroShield;    // 过滤加速度/陀螺仪事件（摇一摇广告）
@property (nonatomic, assign) BOOL hardBlockSensors;    // 直接对 SDK 谎报"设备没有传感器"
@property (nonatomic, assign) BOOL blockStoreJump;      // 拦截 itms-apps:// / App Store 跳转
@property (nonatomic, assign) BOOL aggressiveDismiss;   // 找不到按钮时直接 dismiss 广告 VC
@property (nonatomic, assign) BOOL verboseLog;          // NSLog 调试输出
@property (nonatomic, assign) BOOL enableSDKHook;         // 让第三方广告 SDK 的 show* 方法(返回 void 的)直接空转
@property (nonatomic, assign) BOOL sdkHookDryRun;         // 只记录不拦截（用于探测某个 App 用了哪些 SDK）

@property (nonatomic, assign) double gyroThreshold;     // 触发判定的加速度偏差阈值 (g)
@property (nonatomic, assign) double firstDelay;        // 首次扫描延迟 (s)
@property (nonatomic, assign) int    scanRounds;        // 扫描轮数
@property (nonatomic, assign) double scanInterval;      // 轮间隔 (s)
@property (nonatomic, assign) double scanThrottle;      // 两次扫描之间的最小间隔 (s)

+ (instancetype)shared;
- (void)reload;

@end

#pragma mark - 工具

void ASLog(NSString *fmt, ...);

/// 调度一轮「找跳过按钮并点击」。extraDelay 为额外延迟。
void ASScanAndSkip(double extraDelay);

/// 前台看门狗：在 seconds 秒内每秒扫一次视图树（不依赖 hook 时机，兜底用）
void ASStartWatchdog(NSTimeInterval seconds);

/// 扫描并中和第三方广告 SDK 的 show* 展示入口（穿山甲/优量汇/百青藤/快手/Mintegral…）
/// 可重复调用，内部按类去重，用于接收运行期才 dlopen 进来的 SDK。
void ASInstallSDKHooks(void);

/// 判断 URL 是否为 App Store / iTunes 跳转
BOOL ASIsStoreURL(NSURL *_Nullable url);

/// 判断某个 VC 的类名像不像开屏广告宿主
BOOL ASIsSplashLikeClass(Class cls);

#pragma mark - 传感器 handler 包装
/// 返回一个包装后的 handler：摇动采样被丢弃，静止采样放行。
/// 传 nil 原样返回。
CMAccelerometerHandler ASWrapAccelerometerHandler(CMAccelerometerHandler _Nullable handler);
CMGyroHandler          ASWrapGyroHandler(CMGyroHandler _Nullable handler);
CMDeviceMotionHandler  ASWrapMotionHandler(CMDeviceMotionHandler _Nullable handler);

NS_ASSUME_NONNULL_END
