//
//  ASRootListController.m
//  AdSkipper 设置面板
//

#import "ASRootListController.h"

@implementation ASRootListController

- (NSArray *)specifiers {
    NSArray *s = [super specifiers];
    if (!s) {
        s = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return s;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationItem.title = @"AdSkipper";
}

- (void)resetDefaults {
    NSString *path = @"/var/mobile/Library/Preferences/com.yg.adskipper.plist";
    [[NSFileManager defaultManager] removeItemAtPath:path error:nil];

    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.yg.adskipper/prefsChanged"),
                                         NULL, NULL, true);

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"已恢复默认"
                                                               message:@"配置已清空，重新打开目标 App 生效。"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];

    [self reloadSpecifiers];
}

@end
