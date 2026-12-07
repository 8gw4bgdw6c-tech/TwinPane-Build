#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>

// Preferences is a system private framework, not a third-party tweak dependency.
// Declaration only: verify the superclass on the target SDK/device before release.
@interface PSListController : UIViewController
@end

@interface TPPreferencesController : PSListController
- (void)requestSettings;
@end

@implementation TPPreferencesController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"TwinPane";
    UIView *content = [[UIView alloc] init];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    content.backgroundColor = UIColor.systemBackgroundColor;
    [self.view addSubview:content];
    UILabel *description = [[UILabel alloc] init];
    description.text = @"TwinPane 独立入口\n完整设置与应用列表由 SpringBoard 中的 TwinPane 呈现，不读取 Stheno。\n此页只发送请求，不代表插件已加载或浮窗已创建；若无反应，请核对加载身份及 SpringBoard 日志。";
    description.numberOfLines = 0;
    description.translatesAutoresizingMaskIntoConstraints = NO;
    UIButton *open = [UIButton buttonWithType:UIButtonTypeSystem];
    [open setTitle:@"打开 TwinPane 设置与应用列表" forState:UIControlStateNormal];
    open.accessibilityHint = @"向 SpringBoard 请求显示；不会强制激活应用";
    open.translatesAutoresizingMaskIntoConstraints = NO;
    [open addTarget:self action:@selector(requestSettings) forControlEvents:UIControlEventTouchUpInside];
    [content addSubview:description];
    [content addSubview:open];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [content.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [description.leadingAnchor constraintEqualToAnchor:content.safeAreaLayoutGuide.leadingAnchor constant:20],
        [description.trailingAnchor constraintEqualToAnchor:content.safeAreaLayoutGuide.trailingAnchor constant:-20],
        [description.topAnchor constraintEqualToAnchor:content.safeAreaLayoutGuide.topAnchor constant:24],
        [open.topAnchor constraintEqualToAnchor:description.bottomAnchor constant:24],
        [open.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [open.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
}

- (void)requestSettings {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.twinpane.settings.request"), NULL, NULL, true);
}
@end
