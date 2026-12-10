#import "ASSplashViewController.h"
#import "ASAppDelegate.h"

@interface ASSplashViewController ()
@property (nonatomic, strong) UIButton *skipBtn;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *shakeLabel;
@property (nonatomic, strong) CMMotionManager *motion;
@property (nonatomic, assign) NSInteger remain;
@property (nonatomic, assign) BOOL shakeFired;
@property (nonatomic, assign) NSInteger shakeCount;
@property (nonatomic, strong) NSTimer *timer;
@end

@implementation ASSplashViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.10 green:0.13 blue:0.20 alpha:1.0];

    CGSize sz = [UIScreen mainScreen].bounds.size;

    // 标题
    self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, sz.height * 0.30, sz.width, 60)];
    self.titleLabel.text = @"开 屏 广 告";
    self.titleLabel.textColor = [UIColor whiteColor];
    self.titleLabel.font = [UIFont boldSystemFontOfSize:34];
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:self.titleLabel];

    // 摇一摇提示
    self.shakeLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, sz.height * 0.42, sz.width, 30)];
    self.shakeLabel.text = @"摇一摇手机 → 打开第三方 App";
    self.shakeLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    self.shakeLabel.font = [UIFont systemFontOfSize:15];
    self.shakeLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:self.shakeLabel];

    // 右上角「跳过」按钮 —— AdSkipper 的目标
    CGFloat w = 88, h = 34;
    self.skipBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.skipBtn.frame = CGRectMake(sz.width - w - 16, 54, w, h);
    self.skipBtn.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    self.skipBtn.layer.cornerRadius = h / 2.0;
    self.skipBtn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [self.skipBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.skipBtn addTarget:self
                     action:@selector(skipTapped:)
           forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.skipBtn];

    self.remain = 5;
    [self updateSkipTitle];

    self.timer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                  target:self
                                                selector:@selector(tick)
                                                userInfo:nil
                                                 repeats:YES];

    [self startShakeDetection];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [ASDemoLog.shared add:@"开屏广告页已显示，开始监听摇一摇"];
}

- (void)dealloc {
    [_timer invalidate];
    [_motion stopAccelerometerUpdates];
}

- (void)updateSkipTitle {
    [self.skipBtn setTitle:[NSString stringWithFormat:@"跳过 %ld", (long)self.remain]
                  forState:UIControlStateNormal];
}

- (void)tick {
    self.remain -= 1;
    if (self.remain <= 0) {
        [self finish:NO];
        return;
    }
    [self updateSkipTitle];
}

- (void)skipTapped:(UIButton *)sender {
    [ASDemoLog.shared add:@"用户/AdSkipper 点击了「跳过」"];
    [self finish:YES];
}

- (void)finish:(BOOL)byUser {
    if (self.isBeingDismissed) return;
    [self.timer invalidate];
    self.timer = nil;
    [self.motion stopAccelerometerUpdates];
    self.motion = nil;

    void (^done)(void) = ^{
        if (self.onFinish) self.onFinish(byUser);
        [self dismissViewControllerAnimated:NO completion:nil];
    };
    if ([NSThread isMainThread]) done();
    else dispatch_async(dispatch_get_main_queue(), done);
}

#pragma mark - 摇一摇

- (void)startShakeDetection {
    if (![CMMotionManager new].accelerometerAvailable) {
        [ASDemoLog.shared add:@"本机无加速度计"];
        return;
    }
    self.motion = [CMMotionManager new];
    self.motion.accelerometerUpdateInterval = 1.0 / 30.0;

    __weak typeof(self) weakSelf = self;
    [self.motion startAccelerometerUpdatesToQueue:[NSOperationQueue mainQueue]
                                      withHandler:^(CMAccelerometerData *data, NSError *err) {
        __strong typeof(weakSelf) self2 = weakSelf;
        if (!self2 || !data) return;

        double x = data.acceleration.x;
        double y = data.acceleration.y;
        double z = data.acceleration.z;
        double mag = sqrt(x * x + y * y + z * z);

        // > 2.2g 视为摇一摇。AdSkipper 开启 hardBlockSensors 后这里只会收到 0。
        if (mag > 2.2 && !self2.shakeFired) {
            self2.shakeFired = YES;
            self2.shakeCount += 1;
            [ASDemoLog.shared add:@"*** 摇一摇被触发！（mag=%.2fg）—— AdSkipper 没拦住 ***", mag];
            [self2 showShakeAlert];
        }
    }];
}

- (void)showShakeAlert {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"摇一摇广告"
                         message:@"检测到摇动，正在跳转第三方 App……"
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定"
                                           style:UIAlertActionStyleDefault
                                         handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
