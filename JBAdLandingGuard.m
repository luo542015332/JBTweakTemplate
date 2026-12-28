#import "JBAdLandingGuard.h"
#import "AdBlockManager.h"

// 广告落地页 CTA 文案（国内 App 通用）
static NSArray<NSString *> *JBLandingCTATexts(void) {
    static NSArray<NSString *> *texts = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        texts = @[@"点击进入游戏", @"点击进入直播间", @"点击进入", @"立即进入", @"点击下载",
                  @"立即下载", @"下载游戏", @"免费试玩", @"马上玩", @"立即安装", @"点击安装",
                  @"打开游戏", @"继续游戏", @"点击领取", @"立即领取", @"查看广告", @"去体验",
                  @"领取优惠券", @"点击抢购", @"立即抢购", @"去直播间"];
    });
    return texts;
}

// 广告落地页/广告窗口的类名特征
static NSArray<NSString *> *JBLandingClassTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"landing", @"gamedownload", @"appdownload", @"applanding",
                   @"adweb", @"webad", @"adbrowser", @"adpage", @"adpopup",
                   @"adcontainer", @"admodal", @"interstitial", @"splashad",
                   @"adwindow", @"adcontroller", @"floatad", @"adcard"];
    });
    return tokens;
}

static BOOL JBClassNameMatches(NSString *className, NSArray<NSString *> *tokens) {
    NSString *lower = className.lowercaseString;
    for (NSString *token in tokens) {
        if ([lower containsString:token]) {
            return YES;
        }
    }
    return NO;
}

// 广告跳转 URL 特征：应用商店直链与广告落地页
static NSArray<NSString *> *JBAdLinkTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"itms-apps", @"itms://apps", @"apps.apple.com", @"pangolin",
                   @"csj", @"gdt.qq", @"applovin", @"mintegral", @"adid",
                   @"admob", @"adsdk", @"unionad", @"baidumobad", @"toutiao.com/ads"];
    });
    return tokens;
}

@implementation JBAdLandingGuard

// 找到 view 所属的最近 ViewController
+ (UIViewController *)ownerControllerForView:(UIView *)view {
    UIResponder *responder = view.nextResponder;
    while (responder != nil) {
        if ([responder isKindOfClass:[UIViewController class]]) {
            return (UIViewController *)responder;
        }
        responder = responder.nextResponder;
    }
    return nil;
}

// 关闭落地页：从最外层 present 的控制器往下 dismiss
+ (void)dismissLandingController:(UIViewController *)controller {
    if (controller == nil) {
        return;
    }
    UIViewController *presenting = controller.presentingViewController;
    if (presenting != nil) {
        [presenting dismissViewControllerAnimated:NO completion:nil];
        return;
    }
    // 不是 present 出来的，就从父控制器移除
    UIViewController *parent = controller.parentViewController;
    if (parent != nil) {
        [controller willMoveToParentViewController:nil];
        [controller.view removeFromSuperview];
        [controller removeFromParentViewController];
        return;
    }
    [controller dismissViewControllerAnimated:NO completion:nil];
}

+ (BOOL)isAdCTAView:(UIView *)view {
    if (![JBAdBlockManager enabled]) {
        return NO;
    }
    NSString *text = nil;
    if ([view isKindOfClass:[UIButton class]]) {
        UIButton *button = (UIButton *)view;
        text = button.currentTitle ?: button.titleLabel.text;
    } else if ([view isKindOfClass:[UILabel class]]) {
        text = ((UILabel *)view).text;
    } else if ([view isKindOfClass:[UITextView class]]) {
        text = ((UITextView *)view).text;
    }
    if (text.length == 0) {
        return NO;
    }
    for (NSString *cta in JBLandingCTATexts()) {
        if ([text containsString:cta]) {
            return YES;
        }
    }
    return NO;
}

+ (void)handlePossibleAdCTAInView:(UIView *)view {
    if (![JBAdBlockManager enabled]) {
        return;
    }
    NSString *text = nil;
    if ([view isKindOfClass:[UIButton class]]) {
        UIButton *button = (UIButton *)view;
        text = button.currentTitle ?: button.titleLabel.text;
    } else if ([view isKindOfClass:[UILabel class]]) {
        text = ((UILabel *)view).text;
    } else if ([view isKindOfClass:[UITextView class]]) {
        text = ((UITextView *)view).text;
    }
    if (text.length == 0) {
        return;
    }
    for (NSString *cta in JBLandingCTATexts()) {
        if ([text containsString:cta]) {
            UIViewController *owner = [self ownerControllerForView:view];
            if ([JBAdBlockManager verboseLog]) {
                NSLog(@"[JBTweakTemplate] ad landing CTA '%@' -> dismiss %@",
                      text, owner ? NSStringFromClass([owner class]) : @"nil");
            }
            view.hidden = YES;
            view.userInteractionEnabled = NO;
            // 连同容器一起隐藏：落地页整页消失，feed 里的广告卡片整块不见
            UIView *container = view.superview;
            if (container != nil) {
                container.hidden = YES;
                container.userInteractionEnabled = NO;
            }
            // 若 CTA 位于 feed 列表的 cell 内，把整条广告条目一起隐藏
            UIView *ancestor = view;
            while (ancestor != nil) {
                if ([ancestor isKindOfClass:[UITableViewCell class]] ||
                    [ancestor isKindOfClass:[UICollectionViewCell class]]) {
                    ancestor.hidden = YES;
                    ancestor.userInteractionEnabled = NO;
                    break;
                }
                ancestor = ancestor.superview;
            }
            if (owner != nil) {
                [self dismissLandingController:owner];
            }
            return;
        }
    }
}

+ (BOOL)shouldBlockOpenURL:(NSString *)url {
    if (![JBAdBlockManager enabled] || url.length == 0) {
        return NO;
    }
    NSString *lower = url.lowercaseString;
    for (NSString *token in JBAdLinkTokens()) {
        if ([lower containsString:token]) {
            if ([JBAdBlockManager verboseLog]) {
                NSLog(@"[JBTweakTemplate] blocked openURL: %@", url);
            }
            return YES;
        }
    }
    return NO;
}

+ (BOOL)shouldBlockWebURL:(NSString *)url {
    if (![JBAdBlockManager enabled] || url.length == 0) {
        return NO;
    }
    NSString *lower = url.lowercaseString;
    // 广告落地页常见特征：应用商店跳转、游戏下载域名、广告 SDK 落地页
    for (NSString *token in JBAdLinkTokens()) {
        if ([lower containsString:token]) {
            if ([JBAdBlockManager verboseLog]) {
                NSLog(@"[JBTweakTemplate] blocked web URL: %@", url);
            }
            return YES;
        }
    }
    return NO;
}

+ (NSArray<UIWindow *> *)allWindows {
    NSMutableArray<UIWindow *> *windows = [NSMutableArray array];
    UIApplication *app = [UIApplication sharedApplication];
    for (UIScene *scene in app.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        for (UIWindow *window in windowScene.windows) {
            [windows addObject:window];
        }
    }
    if (windows.count == 0) {
        // 兜底：个别场景 connectedScenes 为空时用旧接口（已弃用，需抑制警告）
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        for (UIWindow *window in app.windows) {
            [windows addObject:window];
        }
#pragma clang diagnostic pop
    }
    return windows;
}

+ (void)scanAdWindows {
    if (![JBAdBlockManager enabled]) {
        return;
    }
    for (UIWindow *window in [self allWindows]) {
        if (window.hidden || window.rootViewController == nil) {
            continue;
        }
        NSString *windowClass = NSStringFromClass([window class]);
        NSString *rootClass = NSStringFromClass([window.rootViewController class]);
        BOOL isAdWindow = JBClassNameMatches(windowClass, JBLandingClassTokens()) ||
                          JBClassNameMatches(rootClass, JBLandingClassTokens());
        if (isAdWindow) {
            if ([JBAdBlockManager verboseLog]) {
                NSLog(@"[JBTweakTemplate] hide ad window: %@ / %@", windowClass, rootClass);
            }
            window.hidden = YES;
            window.rootViewController = nil;
        }
    }
}

@end
