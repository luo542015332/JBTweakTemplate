#import "JBAdLandingGuard.h"
#import "AdBlockManager.h"
#import "JBLogger.h"

// 广告落地页 CTA 文案（国内 App 通用）
static NSArray<NSString *> *JBLandingCTATexts(void) {
    static NSArray<NSString *> *texts = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        texts = @[@"点击进入游戏", @"点击进入直播间", @"点击进入", @"立即进入", @"点击下载",
                  @"立即下载", @"下载游戏", @"免费试玩", @"马上玩", @"立即安装", @"点击安装",
                  @"打开游戏", @"继续游戏", @"点击领取", @"立即领取", @"查看广告", @"去体验",
                  @"领取优惠券", @"点击抢购", @"立即抢购", @"去直播间", @"去玩一把",
                  @"立即试玩", @"点击试玩", @"开玩", @"立即开玩", @"查看板块",
                  @"了解详情", @"立即查看", @"去看看", @"点击查看", @"买它",
                  @"立即咨询", @"进入直播间"];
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
                   @"adwindow", @"adcontroller", @"floatad", @"adcard",
                   @"gamead", @"gamelanding", @"promoad", @"deeplinkad"];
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
                   @"admob", @"adsdk", @"unionad", @"baidumobad", @"toutiao.com/ads",
                   @"gamedl", @"appdl", @"applanding", @"adlanding", @"/landing"];
    });
    return tokens;
}

// 沉浸式广告浮层上的角标文案（如「广告」「直播中」）
static NSArray<NSString *> *JBSplashBadgeTexts(void) {
    static NSArray<NSString *> *texts = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        texts = @[@"广告", @"直播中", @"广告中", @"Ad"];
    });
    return texts;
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

// 提取控件文案（含富文本与无障碍标签，覆盖自绘/SDK 广告按钮）
+ (NSString *)textOfView:(UIView *)view {
    NSString *text = nil;
    if ([view isKindOfClass:[UIButton class]]) {
        UIButton *button = (UIButton *)view;
        text = button.currentTitle ?: button.titleLabel.text;
        if (text.length == 0) {
            text = button.currentAttributedTitle.string;
        }
    }
    if (text.length == 0 && [view isKindOfClass:[UILabel class]]) {
        UILabel *label = (UILabel *)view;
        text = label.text ?: label.attributedText.string;
    }
    if (text.length == 0 && [view isKindOfClass:[UITextView class]]) {
        UITextView *tv = (UITextView *)view;
        text = tv.text ?: tv.attributedText.string;
    }
    if (text.length == 0) {
        text = view.accessibilityLabel;
    }
    return text;
}

+ (BOOL)isAdCTAView:(UIView *)view {
    if (![JBAdBlockManager enabled]) {
        return NO;
    }
    NSString *text = [self textOfView:view];
    if (text.length == 0 || text.length > 20) {
        return NO;
    }
    for (NSString *cta in JBLandingCTATexts()) {
        if ([text containsString:cta]) {
            return YES;
        }
    }
    return NO;
}

// 向上找到承载广告的那一层容器：即「直接挂在 VC 根视图下的那一层」
+ (UIView *)overlayContainerForView:(UIView *)view {
    UIView *current = view;
    while (current.superview != nil) {
        UIView *parent = current.superview;
        if (parent.superview == nil) {
            break; // 已经是窗口根视图
        }
        current = parent;
    }
    return current;
}

+ (void)handlePossibleAdCTAInView:(UIView *)view {
    if (![JBAdBlockManager enabled]) {
        return;
    }
    NSString *text = [self textOfView:view];
    if (text.length == 0) {
        return;
    }
    for (NSString *cta in JBLandingCTATexts()) {
        if ([text containsString:cta]) {
            UIViewController *owner = [self ownerControllerForView:view];
            if ([JBAdBlockManager verboseLog]) {
                NSLog(@"[JBTweakTemplate] ad landing CTA '%@' -> hide overlay (owner %@)",
                      text, owner ? NSStringFromClass([owner class]) : @"nil");
            }
            view.hidden = YES;
            view.userInteractionEnabled = NO;

            // 隐藏 CTA 所在的整块浮层（广告图 + 角标 + CTA 一并消失）
            UIView *container = [self overlayContainerForView:view];
            if (container != nil && container != view) {
                container.hidden = YES;
                container.userInteractionEnabled = NO;
                container.alpha = 0.0;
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

            // 广告是独立控制器（present 出来的）就直接关掉整页
            if (owner != nil && owner.presentingViewController != nil) {
                [self dismissLandingController:owner];
            }
            return;
        }
    }
}

// 递归扫描视图树，隐藏带广告 CTA 的浮层
+ (void)scanViewTreeForAdCTA:(UIView *)root {
    if (root == nil || root.hidden) {
        return;
    }
    if ([self isAdCTAView:root]) {
        [self handlePossibleAdCTAInView:root];
        return;
    }
    for (UIView *subview in root.subviews) {
        [self scanViewTreeForAdCTA:subview];
    }
}

// 判断是否是「沉浸式广告浮层」：
// 条件 = 整屏铺满 + 内部带「广告 / 直播中」角标文案
+ (BOOL)isImmersiveAdOverlay:(UIView *)root {
    if (root == nil || root.hidden || root.bounds.size.width < 1 || root.bounds.size.height < 1) {
        return NO;
    }
    UIWindow *window = root.window;
    if (window == nil) {
        return NO;
    }
    CGRect screen = window.bounds;
    // 未铺满屏幕的不算
    if (root.bounds.size.width < screen.size.width * 0.85 ||
        root.bounds.size.height < screen.size.height * 0.6) {
        return NO;
    }
    // 找角标文案
    __block BOOL hasBadge = NO;
    [self enumerateLabelsInView:root usingBlock:^(UILabel *label) {
        NSString *text = label.text;
        if (text.length == 0 || text.length > 8) {
            return;
        }
        for (NSString *badge in JBSplashBadgeTexts()) {
            if ([text containsString:badge]) {
                hasBadge = YES;
                return;
            }
        }
    }];
    return hasBadge;
}

+ (void)enumerateLabelsInView:(UIView *)view usingBlock:(void (^)(UILabel *label))block {
    if ([view isKindOfClass:[UILabel class]]) {
        block((UILabel *)view);
    }
    for (UIView *subview in view.subviews) {
        [self enumerateLabelsInView:subview usingBlock:block];
    }
}

// 全屏插播广告的倒计时/CTA 文案（如「4s后可继续上滑观看短剧」）
static NSArray<NSString *> *JBAdInterstitialTexts(void) {
    static NSArray<NSString *> *texts = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        texts = @[@"后可继续上滑观看短剧", @"后可继续上滑", @"秒后可继续",
                  @"跳过广告", @"关闭广告", @"广告剩余", @"广告倒计时",
                  @"查看板块", @"了解详情", @"立即下载",
                  // 互动游戏广告 / 游戏落地页（如「点击进入游戏」整屏试玩）
                  @"点击进入游戏", @"趣味玩法", @"快速撸钱", @"主线剧情",
                  @"剧情回顾", @"多倍收益", @"连点器", @"自动点击", @"前往城市"];
    });
    return texts;
}

static void JBCollectViewsWithText(UIView *view, NSArray<NSString *> *tokens,
                                   BOOL badgeMode, NSMutableArray<UIView *> *result) {
    if (view == nil || view.hidden || view.alpha <= 0.01) {
        return;
    }
    NSString *text = [JBAdLandingGuard textOfView:view];
    if (text.length > 0) {
        BOOL hit = NO;
        if (badgeMode) {
            if (text.length <= 6 && [text containsString:@"广告"] &&
                ![text containsString:@"免广告"] && ![text containsString:@"去广告"] &&
                ![text containsString:@"无广告"] && ![text containsString:@"看广告"]) {
                hit = YES;
            }
        } else {
            for (NSString *token in tokens) {
                if ([text containsString:token]) {
                    hit = YES;
                    break;
                }
            }
        }
        if (hit) {
            [result addObject:view];
        }
    }
    for (UIView *sub in view.subviews) {
        JBCollectViewsWithText(sub, tokens, badgeMode, result);
    }
}

// 找到直接挂在 rootView 下的那一层，避免误隐藏整个播放页
static UIView *JBTopLayerUnderRoot(UIView *view, UIView *rootView) {
    UIView *current = view;
    while (current.superview != nil && current.superview != rootView) {
        current = current.superview;
    }
    return current;
}

+ (void)triggerSkipButtonInView:(UIView *)view {
    if ([view isKindOfClass:[UIButton class]]) {
        UIButton *button = (UIButton *)view;
        NSString *title = button.currentTitle ?: button.titleLabel.text;
        if ([title containsString:@"跳过"] || [title containsString:@"关闭"]) {
            [button sendActionsForControlEvents:UIControlEventTouchUpInside];
            return;
        }
    }
    for (UIView *sub in view.subviews) {
        [self triggerSkipButtonInView:sub];
    }
}

// 全屏插播广告：角标「广告」+ 倒计时「Ns后可继续上滑观看短剧」/ CTA
+ (void)scanForInterstitialAd {
    if (![JBAdBlockManager enabled]) {
        return;
    }
    for (UIWindow *window in [self allWindows]) {
        if (window.hidden) {
            continue;
        }
        // 遍历 window 下所有顶层 view，覆盖 present 出来的广告控制器（不在 rootViewController.view 树内）
        for (UIView *topView in window.subviews) {
            if (topView.hidden) {
                continue;
            }
            NSMutableArray<UIView *> *badges = [NSMutableArray array];
            NSMutableArray<UIView *> *hints = [NSMutableArray array];
            JBCollectViewsWithText(topView, nil, YES, badges);
            JBCollectViewsWithText(topView, JBAdInterstitialTexts(), NO, hints);
            if (badges.count == 0 && hints.count == 0) {
                continue;
            }
            NSMutableSet<UIView *> *layers = [NSMutableSet set];
            for (UIView *v in badges) {
                [layers addObject:JBTopLayerUnderRoot(v, topView)];
            }
            for (UIView *v in hints) {
                [layers addObject:JBTopLayerUnderRoot(v, topView)];
            }
            for (UIView *layer in layers) {
                if (layer == nil) {
                    continue;
                }
                UIViewController *owner = [self ownerControllerForView:layer];
                if (layer == topView) {
                    // 只有独立 present 出来的广告/落地页控制器才隐藏整个根视图，避免误伤主播放页
                    BOOL independent = (owner != nil && owner.presentingViewController != nil) ||
                                       JBClassNameMatches(NSStringFromClass([owner class]), JBLandingClassTokens());
                    if (!independent) {
                        continue;
                    }
                    [self dismissLandingController:owner];
                }
                [self triggerSkipButtonInView:layer];
                layer.hidden = YES;
                layer.alpha = 0.0;
                layer.userInteractionEnabled = NO;
                [JBLogger log:@"interstitial ad hidden: layer=%@ owner=%@ badges=%lu hints=%lu",
                 NSStringFromClass([layer class]),
                 owner ? NSStringFromClass([owner class]) : @"?",
                 (unsigned long)badges.count, (unsigned long)hints.count];
            }
        }
    }
}

// 扫描所有窗口，把带广告 CTA 的浮层隐藏掉
+ (void)scanForAdOverlays {
    if (![JBAdBlockManager enabled]) {
        return;
    }
    for (UIWindow *window in [self allWindows]) {
        if (window.hidden) {
            continue;
        }
        for (UIView *topView in window.subviews) {
            [self scanViewTreeForAdCTA:topView];
        }
    }
    [self scanForInterstitialAd];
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
