//
//  Preferences/PSListController.h  — 最小私有头，仅声明本项目用到的接口
//

#import <UIKit/UIKit.h>
#import <Preferences/PSSpecifier.h>

@interface PSListController : UIViewController

- (NSArray *)specifiers;
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)reloadSpecifiers;
- (PSSpecifier *)specifierForID:(NSString *)identifier;

@end
