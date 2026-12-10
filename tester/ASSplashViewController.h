#import <UIKit/UIKit.h>
#import <CoreMotion/CoreMotion.h>

NS_ASSUME_NONNULL_BEGIN

/// 模拟真实 App 的开屏广告页：
///   - 右上角一个「跳过 5」倒计时按钮（AdSkipper 应该自动点掉它）
///   - 页面内跑 CMMotionManager，摇一摇会触发"开屏广告跳转"（AdSkipper 应该拦掉）
@interface ASSplashViewController : UIViewController

@property (nonatomic, copy, nullable) void (^onFinish)(BOOL skippedByUser);

@end

NS_ASSUME_NONNULL_END
