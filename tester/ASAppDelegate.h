#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 全局事件日志：tester 用它把「开屏广告出现 / 被跳过 / 摇一摇触发」显示在界面上，
/// 这样装上 IPA 后一眼就能看出 AdSkipper 有没有干活。
@interface ASDemoLog : NSObject

@property (class, nonatomic, readonly) ASDemoLog *shared;
@property (nonatomic, readonly) NSArray<NSString *> *lines;

- (void)add:(NSString *)fmt, ... NS_FORMAT_FUNCTION(1, 2);
- (void)clear;

@end

extern NSString *const ASDemoLogDidChange;

@interface ASAppDelegate : UIResponder <UIApplicationDelegate>

@property (nonatomic, strong) UIWindow *window;

- (void)presentSplash;

@end

NS_ASSUME_NONNULL_END
