#import "AdSuppressor.h"
#import "JBLogger.h"
#import <objc/runtime.h>

// ---------------------------------------------------------------------------
// 与安卓端 MainHook 完全等价的最小实现：
// 安卓只 hook PrivilegeManager / NsUserInfoDependImpl / NsComicAdDependImpl
// 三个类的 boolean 权益判定，不做 URL 拦截、不做 UI 隐藏、不做播放器置空。
// iOS 端从真机 === AD/VIP CLASS DUMP === 确认对应的三个类：
//   SSShortSeriesPaidNoAdService      —— hasNoAdForShortSeries 对应权益
//   SSBizAdImpl                       —— hasNoAdFollAllScene 对应广告总控
//   SSBizShortVideoCommentAdManager   —— 短视频评论广告抑制
// 只替换下表中精确的 BOOL 判定方法，其它一律不动，避免误伤业务导致闪退。
// ---------------------------------------------------------------------------

static BOOL JBReturnTrue(id self, SEL _cmd) {
    return YES;
}

static BOOL JBReturnFalse(id self, SEL _cmd) {
    return NO;
}

static NSMutableSet<NSString *> *JBHookedSet(void) {
    static NSMutableSet *set = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        set = [NSMutableSet set];
    });
    return set;
}

static BOOL JBMarkHooked(NSString *className, NSString *selectorName) {
    NSString *key = [NSString stringWithFormat:@"%@:%@", className, selectorName];
    NSMutableSet *set = JBHookedSet();
    @synchronized (set) {
        if ([set containsObject:key]) {
            return NO;
        }
        [set addObject:key];
        return YES;
    }
}

// 免广告权益判定 -> YES（对应安卓全场景免广告 TRUE）
static NSSet<NSString *> *JBNoAdYES(NSString *className) {
    if ([className isEqualToString:@"SSShortSeriesPaidNoAdService"]) {
        return [NSSet setWithArray:@[
            @"hasRightForSeriesId:",
            @"shouldSuppressAdsForSeriesId:",
            @"hasAnyRight"
        ]];
    }
    if ([className isEqualToString:@"SSBizShortVideoCommentAdManager"]) {
        return [NSSet setWithArray:@[
            @"shouldSuppressAdsForVideoId:"
        ]];
    }
    if ([className isEqualToString:@"SSBizAdImpl"]) {
        return [NSSet setWithArray:@[
            @"isDisableAuthorAdWithBookId:",
            @"shouldHideInAnimationAtVC:",
            @"isInBottomBannerAdBlackList:readModel:targetPageContext:changeInfo:",
            @"isSkipInsertToReader",
            @"isChapterEndAdFreeInspireCardEnable",
            @"isShowAdFreeEntranceWithAdObj:",
            @"shouldHiddenBottomViewInAd:"
        ]];
    }
    return nil;
}

// 广告展示/下发/插入判定 -> NO（ObjC 语义取反，效果等同安卓不下发广告）
static NSSet<NSString *> *JBAdShowNO(NSString *className) {
    if ([className isEqualToString:@"SSBizAdImpl"]) {
        return [NSSet setWithArray:@[
            @"shouldShowBannerViewOnBDReaderPageChangeWithReadModel:curPageContext:targetPageContext:changeInfo:",
            @"canInsertBannerViewOnBDReaderPageChangeWithReadModel:curPageContext:targetPageContext:changeInfo:",
            @"adOpenWithInspireType:",
            @"adOpenWithInspireType:localBook:",
            @"adOpenWithInspireType:localBook:hotStory:",
            @"showingSplash",
            @"shouldShowSplashAd",
            @"splashShowSuccess",
            @"isCreativePreviewActive",
            @"isAdBaseViewController:",
            @"isReadingAdContentViewController:",
            @"isReadingAdViewController:",
            @"readerInspireIsShowAdEnter",
            @"shouldShowNewHeightForBanner",
            @"hasSplashTask",
            @"isMutliGameAdWithReaderModel:pageContext:",
            @"canShowChapterEndWithChatperIndex:chapterId:bookId:",
            @"isSatiAdOpenWithBookId:",
            @"canPushOnAdPage",
            @"isUGStrategyEnableBannerAdWithReadModel:curPageContext:targetPageContext:",
            @"isNewGameCenterIsOpen",
            @"shouldShowWithCurPageContext:targetPageContext:",
            @"isValidAdGapWithBookId:chapterIndex:pageIndex:pageCount:",
            @"isStoryAdEnable",
            @"isShowInspireAd"
        ]];
    }
    return nil;
}

static void JBHookExactBOOLMethods(NSString *className) {
    Class cls = objc_getClass([className UTF8String]);
    if (cls == Nil) {
        return;
    }
    NSSet<NSString *> *yesSelectors = JBNoAdYES(className);
    NSSet<NSString *> *noSelectors = JBAdShowNO(className);
    if (yesSelectors.count == 0 && noSelectors.count == 0) {
        return;
    }
    NSMutableSet<NSString *> *all = [NSMutableSet set];
    [all addObjectsFromArray:[yesSelectors allObjects]];
    [all addObjectsFromArray:[noSelectors allObjects]];

    for (NSString *name in all) {
        SEL selector = NSSelectorFromString(name);
        Method method = class_getInstanceMethod(cls, selector);
        if (method == NULL) {
            continue;
        }
        const char *types = method_getTypeEncoding(method);
        if (types == NULL || (types[0] != 'B' && types[0] != 'c')) {
            continue;
        }
        if (!JBMarkHooked(className, name)) {
            continue;
        }
        BOOL yes = [yesSelectors containsObject:name];
        class_replaceMethod(cls, selector, yes ? (IMP)JBReturnTrue : (IMP)JBReturnFalse, types);
        [JBLogger log:@"ANDROID-MODE %@ -> %@ -%@",
         yes ? @"BOOL YES" : @"BOOL NO", className, name];
    }
}

@implementation JBAdSuppressor

+ (void)install {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CFBooleanRef value = (CFBooleanRef)CFPreferencesCopyAppValue(
            CFSTR("AdSuppressorEnabled"), CFSTR("com.local.jbtweaktemplate"));
        BOOL enabled = (value != NULL) ? CFBooleanGetValue(value) : YES;
        if (value != NULL) {
            CFRelease(value);
        }
        if (!enabled) {
            [JBLogger log:@"ad suppressor disabled"];
            return;
        }
        [self scanRuntime];
        // 只补扫懒加载的权益类，不做全量类扫描
        NSArray<NSNumber *> *delays = @[@0.5, @2.0, @6.0];
        for (NSNumber *delay in delays) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                         (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                           dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                @autoreleasepool {
                    [self scanRuntime];
                }
            });
        }
    });
}

+ (void)scanRuntime {
    JBHookExactBOOLMethods(@"SSShortSeriesPaidNoAdService");
    JBHookExactBOOLMethods(@"SSBizAdImpl");
    JBHookExactBOOLMethods(@"SSBizShortVideoCommentAdManager");
    [JBLogger log:@"ANDROID-MODE scan done: %lu methods hooked",
     (unsigned long)JBHookedSet().count];
}

@end
