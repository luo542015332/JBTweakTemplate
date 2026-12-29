#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#include <stdio.h>
#include <syslog.h>
#import "AdBlockManager.h"
#import "AdSuppressor.h"
#import "JBAdLandingGuard.h"
#import "JBFeedFilter.h"
#import "JBLogger.h"

static BOOL JBTweakEnabled(void) {
    CFBooleanRef value = (CFBooleanRef)CFPreferencesCopyAppValue(
        CFSTR("Enabled"), CFSTR("com.local.jbtweaktemplate"));
    BOOL enabled = (value != NULL) ? CFBooleanGetValue(value) : YES;
    if (value != NULL) {
        CFRelease(value);
    }
    return enabled;
}

static BOOL JBVerboseLogEnabled(void) {
    return [JBAdBlockManager verboseLog];
}

static NSMutableDictionary<NSString *, NSNumber *> *JBClassCache(void) {
    static NSMutableDictionary *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [NSMutableDictionary dictionary];
    });
    return cache;
}

// key = "view:<ClassName>" / "cell:<ClassName>"，缓存命中结果避免重复字符串匹配
static BOOL JBShouldHideClass(NSString *className, NSArray<NSString *> *keywords, NSString *cacheKey) {
    NSMutableDictionary *cache = JBClassCache();
    NSNumber *cached = cache[cacheKey];
    if (cached != nil) {
        return cached.boolValue;
    }
    BOOL matched = [JBAdBlockManager matchesClassName:className against:keywords];
    cache[cacheKey] = @(matched);
    if (JBVerboseLogEnabled()) {
        NSLog(@"[JBTweakTemplate] %@ class: %@%@",
              [cacheKey hasPrefix:@"cell"] ? @"cell" : @"view",
              className, matched ? @" (BLOCKED)" : @"");
    }
    return matched;
}

static BOOL JBShouldHideView(UIView *view) {
    NSString *name = NSStringFromClass([view class]);
    return JBShouldHideClass(name, [JBAdBlockManager viewClassKeywords],
                              [@"view:" stringByAppendingString:name]);
}

static BOOL JBShouldHideCell(id cell) {
    NSString *name = NSStringFromClass([cell class]);
    return JBShouldHideClass(name, [JBAdBlockManager cellClassKeywords],
                              [@"cell:" stringByAppendingString:name]);
}

static void JBApplyHide(UIView *view) {
    view.hidden = YES;
    view.alpha = 0.0;
    view.userInteractionEnabled = NO;
}

%hook UIApplication

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    BOOL result = %orig;
    if (JBTweakEnabled()) {
        [JBLogger log:@"injected into %@, adBlock=%d",
         [[NSBundle mainBundle] bundleIdentifier] ?: @"?", [JBAdBlockManager enabled]];
    }
    return result;
}

%end

%hook UIView

- (void)didMoveToWindow {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled] && JBShouldHideView(self)) {
        JBApplyHide(self);
    }
}

%end

// Feed 列表中的广告条目：按 cell 类名隐藏整条广告
%hook UITableViewCell

- (void)didMoveToWindow {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled] && JBShouldHideCell(self)) {
        JBApplyHide(self);
    }
}

%end

%hook UICollectionViewCell

- (void)didMoveToWindow {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled] && JBShouldHideCell(self)) {
        JBApplyHide(self);
    }
}

%end

// 弹窗式广告：广告控制器出现时直接关掉
%hook UIViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (!JBTweakEnabled() || ![JBAdBlockManager enabled]) {
        return;
    }
    NSString *name = NSStringFromClass([self class]);
    NSArray<NSString *> *popupKeywords = @[@"admodal", @"adpopup", @"adsplash",
                                           @"advertview", @"adpage", @"interstitial"];
    if ([JBAdBlockManager matchesClassName:name against:popupKeywords]) {
        if (JBVerboseLogEnabled()) {
            NSLog(@"[JBTweakTemplate] dismiss ad controller: %@", name);
        }
        [self dismissViewControllerAnimated:NO completion:nil];
    }
}

%end

// 视频内广告：中文「广告」角标 / "广告" 文案所在的控件整块隐藏
static void JBHideByAdText(UIView *view) {
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *label = (UILabel *)view;
        NSString *text = label.text;
        if (text.length == 0 || text.length > 12) {
            return;
        }
        if ([text containsString:@"广告"] || [text.lowercaseString isEqualToString:@"ad"]) {
            UIView *container = view.superview ?: view;
            if (JBVerboseLogEnabled()) {
                NSLog(@"[JBTweakTemplate] hide ad label container: %@", NSStringFromClass([container class]));
            }
            JBApplyHide(container);
        }
    }
}

%hook UILabel

- (void)setText:(NSString *)text {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled]) {
        JBHideByAdText(self);
        // 「点击进入直播间」这类 CTA 文案出现在标签上时，同样关掉整块广告
        if ([JBAdLandingGuard isAdCTAView:self]) {
            [JBAdLandingGuard handlePossibleAdCTAInView:self];
        }
    }
}

- (void)setAttributedText:(NSAttributedString *)attributedText {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled]) {
        JBHideByAdText(self);
        if ([JBAdLandingGuard isAdCTAView:self]) {
            [JBAdLandingGuard handlePossibleAdCTAInView:self];
        }
    }
}

- (void)didMoveToWindow {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled]) {
        JBHideByAdText(self);
        if ([JBAdLandingGuard isAdCTAView:self]) {
            [JBAdLandingGuard handlePossibleAdCTAInView:self];
        }
    }
}

%end

// 广告落地页 CTA 按钮：出现即隐藏整块广告浮层，点击也不放行
%hook UIButton

- (BOOL)sendAction:(SEL)action to:(id)target forEvent:(UIEvent *)event {
    if (JBTweakEnabled() && [JBAdBlockManager enabled] && [JBAdLandingGuard isAdCTAView:self]) {
        [JBAdLandingGuard handlePossibleAdCTAInView:self];
        return YES;
    }
    return %orig;
}

- (void)setAttributedTitle:(NSAttributedString *)title forState:(UIControlState)state {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled] && [JBAdLandingGuard isAdCTAView:self]) {
        [JBAdLandingGuard handlePossibleAdCTAInView:self];
    }
}

- (void)didMoveToWindow {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled] && [JBAdLandingGuard isAdCTAView:self]) {
        [JBAdLandingGuard handlePossibleAdCTAInView:self];
    }
}

%end

// 广告跳转拦截：应用商店直链 / 广告落地页 URL
%hook UIApplication

- (BOOL)openURL:(NSURL *)url {
    if (JBTweakEnabled() && [JBAdLandingGuard shouldBlockOpenURL:url.absoluteString]) {
        return NO;
    }
    return %orig;
}

- (void)openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenExternalURLOptionsKey, id> *)options
        completionHandler:(void (^)(BOOL))completion {
    if (JBTweakEnabled() && [JBAdLandingGuard shouldBlockOpenURL:url.absoluteString]) {
        if (completion) {
            completion(NO);
        }
        return;
    }
    %orig;
}

%end

// 广告 SDK 自建窗口：出现即隐藏
%hook UIWindow

- (void)didMoveToWindow {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [JBAdLandingGuard scanAdWindows];
            [JBAdLandingGuard scanForAdOverlays];
        });
    }
}

%end

// 定期扫一遍视图树，兜住晚于按钮出现的广告浮层（节流到每 0.6 秒一次）
static void JBScanAdOverlaysThrottled(void) {
    static NSTimeInterval last = 0;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now - last < 0.6) {
        return;
    }
    last = now;
    [JBAdLandingGuard scanForAdOverlays];
}

%hook UIViewController

- (void)viewDidLayoutSubviews {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled]) {
        JBScanAdOverlaysThrottled();
    }
}

%end

// 广告落地页若是 WKWebView 渲染：拦掉广告页面的加载
%hook WKWebView

- (void)loadRequest:(NSURLRequest *)request {
    if (JBTweakEnabled() && [JBAdLandingGuard shouldBlockWebURL:request.URL.absoluteString]) {
        return;
    }
    %orig;
}

- (void)loadURL:(NSURL *)url {
    if (JBTweakEnabled() && [JBAdLandingGuard shouldBlockWebURL:url.absoluteString]) {
        return;
    }
    %orig;
}

- (void)loadHTMLString:(NSString *)htmlString baseURL:(NSURL *)baseURL {
    if (JBTweakEnabled() && [JBAdLandingGuard shouldBlockWebURL:baseURL.absoluteString]) {
        return;
    }
    %orig;
}

// 广告页开始导航时直接停掉，并隐藏承载它的视图
- (void)didStartProvisionalNavigation:(WKNavigation *)navigation {
    %orig;
    if (!JBTweakEnabled() || ![JBAdBlockManager enabled]) {
        return;
    }
    NSURL *url = self.URL;
    if ([JBAdLandingGuard shouldBlockWebURL:url.absoluteString]) {
        [self stopLoading];
        UIView *container = self.superview ?: self;
        container.hidden = YES;
        container.userInteractionEnabled = NO;
    }
}

%end

// ---------------------------------------------------------------------------
// 数据流去广告（对齐安卓：广告在 feed 数据内，从解析结果里直接剔除广告 item）
// ---------------------------------------------------------------------------
%hook NSJSONSerialization

+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)opt error:(NSError **)error {
    id result = %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled] && [JBFeedFilter enabled]) {
        return [JBFeedFilter cleanJSONObject:result];
    }
    return result;
}

+ (id)JSONObjectWithStream:(NSInputStream *)stream options:(NSJSONReadingOptions)opt error:(NSError **)error {
    id result = %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled] && [JBFeedFilter enabled]) {
        return [JBFeedFilter cleanJSONObject:result];
    }
    return result;
}

%end

%ctor {
    // 纯 C 探针：不依赖 Foundation / 业务代码，只要 dylib 被 dlopen 就必落盘
    {
        const char *bundle = [[[NSBundle mainBundle] bundleIdentifier] ?: @"?" UTF8String];
        const char *paths[] = {
            "/var/mobile/Documents/JB_PROBE.txt",
            "/var/mobile/Media/JB_PROBE.txt",
            "/tmp/JB_PROBE.txt"
        };
        for (int i = 0; i < 3; i++) {
            FILE *fp = fopen(paths[i], "w");
            if (fp) {
                fprintf(fp, "JBTweakTemplate CTOR RAN\nbundle=%s\n", bundle ? bundle : "?");
                fclose(fp);
            }
        }
        syslog(LOG_ERR, "[JBTweakTemplate] CTOR PROBE RAN bundle=%s", bundle ? bundle : "?");
    }
    [JBAdBlockManager registerProtocol];
    [JBAdSuppressor install];
    [JBLogger log:@"=== INJECTED === enabled=%d bundle=%@ logPath=%@",
     JBTweakEnabled(), [[NSBundle mainBundle] bundleIdentifier] ?: @"?", [JBLogger logFilePath]];
}
