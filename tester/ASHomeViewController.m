#import "ASHomeViewController.h"
#import "ASAppDelegate.h"
#import "ASSplashViewController.h"

@interface ASHomeViewController () <UITableViewDataSource>
@property (nonatomic, strong) UILabel *headerLabel;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) NSArray<NSString *> *rows;
@property (nonatomic, assign) NSInteger skipped;
@end

@implementation ASHomeViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    CGSize sz = [UIScreen mainScreen].bounds.size;
    CGFloat top = 70;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, top, sz.width - 40, 34)];
    title.text = @"AdSkipper 测试台";
    title.font = [UIFont boldSystemFontOfSize:26];
    [self.view addSubview:title];
    top += 40;

    self.headerLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, top, sz.width - 40, 44)];
    self.headerLabel.numberOfLines = 2;
    self.headerLabel.font = [UIFont systemFontOfSize:14];
    self.headerLabel.textColor = [UIColor secondaryLabelColor];
    [self.view addSubview:self.headerLabel];
    top += 52;

    UIButton *replay = [UIButton buttonWithType:UIButtonTypeSystem];
    replay.frame = CGRectMake(20, top, (sz.width - 52) / 2, 44);
    replay.backgroundColor = [UIColor systemBlueColor];
    replay.layer.cornerRadius = 10;
    [replay setTitle:@"重新播放开屏广告" forState:UIControlStateNormal];
    [replay setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [replay addTarget:self action:@selector(replay) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:replay];

    UIButton *clear = [UIButton buttonWithType:UIButtonTypeSystem];
    clear.frame = CGRectMake(sz.width / 2 + 6, top, (sz.width - 52) / 2, 44);
    clear.backgroundColor = [UIColor secondarySystemBackgroundColor];
    clear.layer.cornerRadius = 10;
    [clear setTitle:@"清空日志" forState:UIControlStateNormal];
    [clear addTarget:self action:@selector(clearLog) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:clear];
    top += 56;

    self.table = [[UITableView alloc] initWithFrame:CGRectMake(0, top, sz.width, sz.height - top)
                                              style:UITableViewStylePlain];
    self.table.dataSource = self;
    self.table.rowHeight = 30;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    [self.view addSubview:self.table];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(refresh)
                                                 name:ASDemoLogDidChange
                                               object:nil];
    [self refresh];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)replay {
    [ASDemoLog.shared add:@"--- 手动重播开屏广告 ---"];
    ASSplashViewController *vc = [ASSplashViewController new];
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    __weak typeof(self) ws = self;
    vc.onFinish = ^(BOOL byUser) {
        if (byUser) ws.skipped += 1;
        [ws refresh];
    };
    [self presentViewController:vc animated:NO completion:nil];
}

- (void)clearLog {
    [ASDemoLog.shared clear];
}

- (void)refresh {
    self.rows = ASDemoLog.shared.lines;
    [self.table reloadData];
    self.headerLabel.text = [NSString stringWithFormat:
        @"启动会自动弹一次开屏广告。\n跳过次数：%ld    日志条数：%lu",
        (long)self.skipped, (unsigned long)self.rows.count];
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    return self.rows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    static NSString *cid = @"log";
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                      reuseIdentifier:cid];
        cell.textLabel.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
        cell.textLabel.numberOfLines = 1;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    NSString *line = self.rows[ip.row];
    cell.textLabel.text = line;
    cell.textLabel.textColor = [line containsString:@"***"]
        ? [UIColor systemRedColor]
        : [UIColor labelColor];
    return cell;
}

@end
