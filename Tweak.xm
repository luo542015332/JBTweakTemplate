#import <UIKit/UIKit.h>
#import "AdBlockManager.h"
#import "AdSuppressor.h"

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
        NSLog(@"[JBTweakTemplate] injected into %@, adBlock=%d",
              [[NSBundle mainBundle] bundleIdentifier], [JBAdBlockManager enabled]);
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
    }
}

- (void)didMoveToWindow {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled]) {
        JBHideByAdText(self);
    }
}

%end

%ctor {
    [JBAdBlockManager registerProtocol];
    [JBAdSuppressor install];
    NSLog(@"[JBTweakTemplate] ctor enabled=%d", JBTweakEnabled());
}
