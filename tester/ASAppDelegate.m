#import "ASAppDelegate.h"
#import "ASHomeViewController.h"
#import "ASSplashViewController.h"

NSString *const ASDemoLogDidChange = @"ASDemoLogDidChange";

#pragma mark - ASDemoLog

@interface ASDemoLog ()
@property (nonatomic, strong) NSMutableArray<NSString *> *buf;
@end

@implementation ASDemoLog

+ (ASDemoLog *)shared {
    static ASDemoLog *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [ASDemoLog new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _buf = [NSMutableArray array];
    }
    return self;
}

- (NSArray<NSString *> *)lines {
    return [_buf copy];
}

- (void)add:(NSString *)fmt, ... {
    va_list ap;
    va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);

    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"HH:mm:ss";
    NSString *stamp = [df stringFromDate:[NSDate date]];

    dispatch_async(dispatch_get_main_queue(), ^{
        [self.buf insertObject:[NSString stringWithFormat:@"%@  %@", stamp, s] atIndex:0];
        if (self.buf.count > 100) [self.buf removeLastObject];
        [[NSNotificationCenter defaultCenter] postNotificationName:ASDemoLogDidChange object:nil];
    });
    NSLog(@"[Tester] %@", s);
}

- (void)clear {
    [self.buf removeAllObjects];
    [[NSNotificationCenter defaultCenter] postNotificationName:ASDemoLogDidChange object:nil];
}

@end

#pragma mark - ASAppDelegate

@implementation ASAppDelegate

- (BOOL)application:(UIApplication *)app
didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [ASHomeViewController new];
    [self.window makeKeyAndVisible];

    [ASDemoLog.shared add:@"App 启动"];
    [self performSelector:@selector(presentSplash) withObject:nil afterDelay:0.8];
    return YES;
}

- (void)presentSplash {
    UIViewController *root = self.window.rootViewController;
    if (!root || root.presentedViewController) return;

    ASSplashViewController *vc = [ASSplashViewController new];
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    [ASDemoLog.shared add:@"开屏广告出现（等 5 秒 / 或自动跳过）"];
    [root presentViewController:vc animated:NO completion:nil];
}

@end
