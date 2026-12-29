#import "AdSuppressor.h"
#import "JBLogger.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

static BOOL JBIsAppOwnClass(Class cls);

// ---------------------------------------------------------------------------
// 对齐 Android 端 MainHook 的原理：
// 安卓是 hook NsComicAdDependImpl / PrivilegeManager / NsUserInfoDependImpl，
// 让 App 认为自己拥有 hasNoAdFollAllScene / hasNoAdForShortSeries 等全场景免广告权益，
// App 于是从数据源头就不下发、不插入广告 item。
// iOS 端类名不同，因此扫描 App 自有类，按方法名与返回类型匹配同等语义的判定方法。
// ---------------------------------------------------------------------------

// 免广告 / VIP 权益判定：BOOL 返回 YES
static NSArray<NSString *> *JBVipEntitlementTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"noad", @"adfree", @"withoutad", @"removead", @"disablead",
                   @"closead", @"hidead", @"skipad", @"hasnoad", @"isnoad",
                   @"noadfollallscene", @"noadforshortseries", @"hasnoadfollallscene",
                   @"hasnoadforshortseries", @"freead", @"nofeedad", @"novideoad",
                   @"isvip", @"isanyvip", @"isvipuser", @"hasvip", @"vipuser",
                   @"issvip", @"issupervip", @"hasprivilege", @"isprivilege",
                   @"canreadshortstory", @"hasvipshortseriesprivilege", @"unlockadfree"];
    });
    return tokens;
}

// 广告存在 / 展示判定：BOOL 返回 NO
static NSArray<NSString *> *JBAdDecisionTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"isad", @"hasad", @"isads", @"hasadvert", @"containsad",
                   @"isadvideo", @"isadplay", @"isadepisode", @"isaditem",
                   @"isadvertisement", @"isadtag", @"hasadtag", @"adflag",
                   @"isadslot", @"isadcard", @"isadmob", @"isadnative",
                   @"shouldshowad", @"needshowad", @"canshowad", @"isshowad",
                   @"shouldinsertad", @"needinsertad", @"shouldrequestad",
                   @"needrequestad", @"shouldloadad", @"needloadad",
                   @"advisible", @"showad", @"insertad", @"requestad", @"loadad",
                   @"iscommercial", @"hasadvertisement"];
    });
    return tokens;
}

// 广告数据：返回对象，命中后强制 nil
static NSArray<NSString *> *JBAdDataTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"adurl", @"adlink", @"adclickurl", @"adtrackurl", @"adlandingurl",
                   @"admaterial", @"adimage", @"adcover", @"adcoverurl", @"adimageurl",
                   @"advideourl", @"adplayurl", @"advideoid", @"adcreativeid", @"adid",
                   @"adtitle", @"adsubtitle", @"addesc", @"adtext", @"adbody",
                   @"adicon", @"adlogo", @"adtype", @"adtag", @"adstyle", @"adreport",
                   @"adtarget", @"adlandingpage", @"adgameurl", @"adpackage",
                   @"adinfo", @"addata", @"adresponse", @"adconfig", @"admaterialmodel",
                   @"adlistmodel", @"admodel", @"aditemmodel"];
    });
    return tokens;
}

// 广告列表：返回集合，命中后强制空数组
static NSArray<NSString *> *JBAdListTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"adlist", @"aditems", @"adfeed", @"adfeeds", @"adcontents",
                   @"adcells", @"getads", @"fetchads", @"requestads", @"loadads",
                   @"queryads", @"admaterials", @"adcards", @"adslots",
                   @"recommendads", @"splashads", @"rewardads", @"feedads",
                   @"advertlist", @"admodules"];
    });
    return tokens;
}

// 广告播放/容器类名片段：这些类里的无参 void 展示入口直接置空
static NSArray<NSString *> *JBAdPlayerClassTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"adplayer", @"adplay", @"advideoplayer", @"adsplashplayer",
                   @"admedia", @"admanager", @"adcontroller", @"adcontainer",
                   @"admob", @"adslot", @"adview", @"adcard", @"adsdk",
                   @"adloader", @"adservice", @"adrender", @"adfeed"];
    });
    return tokens;
}

static BOOL JBNameContainsToken(NSString *lower, NSArray<NSString *> *tokens) {
    for (NSString *token in tokens) {
        if ([lower containsString:token]) {
            return YES;
        }
    }
    return NO;
}

static NSMutableSet<NSString *> *JBHookedSet(void) {
    static NSMutableSet *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSMutableSet set];
    });
    return set;
}

// ---------------------------------------------------------------------------
// 替换实现
// ---------------------------------------------------------------------------

static id JBReturnNil(id self, SEL _cmd) {
    return nil;
}

static BOOL JBReturnTrue(id self, SEL _cmd) {
    return YES;
}

static BOOL JBReturnFalse(id self, SEL _cmd) {
    return NO;
}

static id JBReturnEmptyArray(id self, SEL _cmd) {
    return @[];
}

static void JBReturnVoid(id self, SEL _cmd) {
}

// 对齐安卓：反射构造 VipInfoModel 并作为单例返回
static Class JBFakeVipClass(void) {
    static Class cls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        int count = objc_getClassList(NULL, 0);
        if (count <= 0) {
            return;
        }
        Class *classes = (Class *)malloc(sizeof(Class) * (size_t)count);
        if (classes == NULL) {
            return;
        }
        count = objc_getClassList(classes, count);
        for (int i = 0; i < count; i++) {
            Class c = classes[i];
            if (!JBIsAppOwnClass(c)) {
                continue;
            }
            NSString *lower = NSStringFromClass(c).lowercaseString;
            if ([lower containsString:@"vipinfo"] || [lower containsString:@"vipmodel"] ||
                [lower containsString:@"privilegeinfo"] || [lower containsString:@"vipusermodel"] ||
                [lower containsString:@"membershipmodel"]) {
                cls = c;
                break;
            }
        }
        free(classes);
    });
    return cls;
}

static id JBReturnFakeVip(id self, SEL _cmd) {
    static id fake = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class cls = JBFakeVipClass();
        if (cls != Nil) {
            fake = class_createInstance(cls, 0);
        }
    });
    return fake;
}

static id JBReturnFakeVipList(id self, SEL _cmd) {
    id fake = JBReturnFakeVip(self, _cmd);
    return fake != nil ? @[fake] : @[];
}

// ---------------------------------------------------------------------------
// 扫描
// ---------------------------------------------------------------------------

static NSString *JBMainBundlePath(void) {
    static NSString *path = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        path = [[NSBundle mainBundle] bundlePath] ?: @"";
    });
    return path;
}

static BOOL JBIsAppOwnClass(Class cls) {
    const char *image = class_getImageName(cls);
    if (image == NULL) {
        return NO;
    }
    NSString *imageName = [NSString stringWithUTF8String:image];
    NSString *bundle = JBMainBundlePath();
    if (bundle.length > 0 && [imageName hasPrefix:bundle]) {
        return YES;
    }
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
    if (bid.length > 0 && [imageName containsString:bid]) {
        return YES;
    }
    return NO;
}

static BOOL JBMarkHooked(Class cls, SEL selector) {
    NSString *key = [NSString stringWithFormat:@"%@:%@",
                     NSStringFromClass(cls), NSStringFromSelector(selector)];
    NSMutableSet *set = JBHookedSet();
    @synchronized (set) {
        if ([set containsObject:key]) {
            return NO;
        }
        [set addObject:key];
        return YES;
    }
}

// ---------------------------------------------------------------------------
// 与安卓 MainHook.hookClass 完全等价的整类接管：
// 安卓锁定 PrivilegeManager / NsUserInfoDependImpl / NsComicAdDependImpl，
// 对这三个类的全部 declared methods 按返回类型替换：
//   boolean -> TRUE、List -> [fakeVip]、VipInfoModel -> fakeVip
// iOS 以类名语义定位对应权益/广告依赖类，按同样的返回类型规则替换。
// ---------------------------------------------------------------------------
static NSArray<NSString *> *JBEntitlementClassTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tokens = @[@"privilege", @"vip", @"noad", @"adfree",
                   @"addepend", @"userinfodepend", @"adconfig",
                   @"admanager", @"adservice", @"adimpl"];
    });
    return tokens;
}

static BOOL JBIsEntitlementClass(NSString *lowerClass) {
    if ([lowerClass containsString:@"viewcontroller"] ||
        [lowerClass containsString:@"view"] ||
        [lowerClass containsString:@"cell"]) {
        return NO;
    }
    return JBNameContainsToken(lowerClass, JBEntitlementClassTokens());
}

static void JBHookEntitlementClass(Class cls) {
    NSString *className = NSStringFromClass(cls);
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    if (methods == NULL) {
        return;
    }
    for (unsigned int i = 0; i < count; i++) {
        SEL selector = method_getName(methods[i]);
        const char *types = method_getTypeEncoding(methods[i]);
        if (types == NULL) {
            continue;
        }
        char ret = types[0];
        NSString *name = NSStringFromSelector(selector);
        NSString *lower = name.lowercaseString;

        // 1) 所有 BOOL / boolean 判定 -> YES（等价安卓 lambda2，不限方法名）
        if (ret == 'B') {
            if (JBMarkHooked(cls, selector)) {
                class_replaceMethod(cls, selector, (IMP)JBReturnTrue, types);
                [JBLogger log:@"ANDROID-MODE BOOL YES -> %@ -%@", className, name];
            }
            continue;
        }
        if (ret != '@') {
            continue;
        }
        NSString *enc = [NSString stringWithUTF8String:types];
        NSString *retClass = @"";
        NSRange q = [enc rangeOfString:@"@\""];
        if (q.location != NSNotFound) {
            NSRange rest = NSMakeRange(q.location + 2, enc.length - q.location - 2);
            NSRange end = [enc rangeOfString:@"\"" options:0 range:rest];
            if (end.location != NSNotFound) {
                retClass = [[enc substringWithRange:NSMakeRange(rest.location, end.location - rest.location)] lowercaseString];
            }
        }
        // 2) 返回 VIP 权益模型 -> 假 VipInfoModel（等价安卓 lambda0）
        if ([retClass containsString:@"vip"] || [retClass containsString:@"privilege"]) {
            if (JBMarkHooked(cls, selector)) {
                class_replaceMethod(cls, selector, (IMP)JBReturnFakeVip, types);
                [JBLogger log:@"ANDROID-MODE VIP OBJ -> %@ -%@", className, name];
            }
            continue;
        }
        // 3) 返回权益列表 -> [假VIP]（等价安卓 lambda1）
        if ([lower containsString:@"list"] || [lower containsString:@"array"] ||
            [lower containsString:@"items"] || [lower containsString:@"vips"] ||
            [lower containsString:@"privileges"]) {
            if (JBMarkHooked(cls, selector)) {
                class_replaceMethod(cls, selector, (IMP)JBReturnFakeVipList, types);
                [JBLogger log:@"ANDROID-MODE VIP LIST -> %@ -%@", className, name];
            }
        }
    }
    free(methods);
}

@interface JBAdSuppressor ()
+ (void)dumpAdRelatedClasses;
@end

@implementation JBAdSuppressor

+ (void)hookDataMethodsOfClass:(Class)cls {
    NSString *className = NSStringFromClass(cls);
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    if (methods == NULL) {
        return;
    }
    for (unsigned int i = 0; i < count; i++) {
        SEL selector = method_getName(methods[i]);
        const char *types = method_getTypeEncoding(methods[i]);
        if (types == NULL) {
            continue;
        }
        char returnType = types[0];
        NSString *name = NSStringFromSelector(selector);
        NSString *lower = name.lowercaseString;

        // 1) 免广告权益判定 → YES（安卓 hasNoAdFollAllScene / isVip 等价）
        if (returnType == 'B' || returnType == 'c') {
            if (JBNameContainsToken(lower, JBVipEntitlementTokens())) {
                if (JBMarkHooked(cls, selector)) {
                    class_replaceMethod(cls, selector, (IMP)JBReturnTrue, types);
                    [JBLogger log:@"VIP/NOAD YES -> %@ -%@", className, name];
                }
                continue;
            }
            // 2) 广告展示/存在判定 → NO
            if (JBNameContainsToken(lower, JBAdDecisionTokens())) {
                if (JBMarkHooked(cls, selector)) {
                    class_replaceMethod(cls, selector, (IMP)JBReturnFalse, types);
                    [JBLogger log:@"AD NO -> %@ -%@", className, name];
                }
                continue;
            }
        }
        // 3) 广告数据对象 → nil
        if (returnType == '@' && JBNameContainsToken(lower, JBAdDataTokens())) {
            if (JBMarkHooked(cls, selector)) {
                class_replaceMethod(cls, selector, (IMP)JBReturnNil, types);
                [JBLogger log:@"AD DATA nil -> %@ -%@", className, name];
            }
            continue;
        }
        // 4) 广告列表 → 空数组
        if (returnType == '@' && JBNameContainsToken(lower, JBAdListTokens())) {
            if (JBMarkHooked(cls, selector)) {
                class_replaceMethod(cls, selector, (IMP)JBReturnEmptyArray, types);
                [JBLogger log:@"AD LIST empty -> %@ -%@", className, name];
            }
        }
    }
    free(methods);
}

+ (void)hookAdPlayerClass:(Class)cls {
    NSString *className = NSStringFromClass(cls);
    NSString *lowerClass = className.lowercaseString;
    if (!JBNameContainsToken(lowerClass, JBAdPlayerClassTokens())) {
        return;
    }
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    if (methods == NULL) {
        return;
    }
    for (unsigned int i = 0; i < count; i++) {
        SEL selector = method_getName(methods[i]);
        const char *types = method_getTypeEncoding(methods[i]);
        if (types == NULL) {
            continue;
        }
        if (method_getNumberOfArguments(methods[i]) != 2 || types[0] != 'v') {
            continue;
        }
        NSString *name = NSStringFromSelector(selector);
        NSString *lower = name.lowercaseString;
        if ([lower hasPrefix:@"play"] || [lower hasPrefix:@"start"] ||
            [lower hasPrefix:@"show"] || [lower hasPrefix:@"load"] ||
            [lower hasPrefix:@"insert"] || [lower hasPrefix:@"request"] ||
            [lower hasPrefix:@"report"]) {
            if (JBMarkHooked(cls, selector)) {
                class_replaceMethod(cls, selector, (IMP)JBReturnVoid, types);
                [JBLogger log:@"AD PLAYER noop -> %@ -%@", className, name];
            }
        }
    }
    free(methods);
}

+ (void)scanRuntime {
    int count = objc_getClassList(NULL, 0);
    if (count <= 0) {
        return;
    }
    Class *classes = (Class *)malloc(sizeof(Class) * (size_t)count);
    if (classes == NULL) {
        return;
    }
    count = objc_getClassList(classes, count);

    NSUInteger scanned = 0;
    NSUInteger entitlementClasses = 0;
    for (int i = 0; i < count; i++) {
        Class cls = classes[i];
        if (!JBIsAppOwnClass(cls)) {
            continue;
        }
        NSString *lowerClass = NSStringFromClass(cls).lowercaseString;
        if (JBIsEntitlementClass(lowerClass)) {
            JBHookEntitlementClass(cls);
            entitlementClasses++;
        }
        [self hookDataMethodsOfClass:cls];
        [self hookAdPlayerClass:cls];
        scanned++;
    }
    free(classes);
    [JBLogger log:@"runtime scan: %lu app classes, %lu entitlement classes, %lu methods hooked",
     (unsigned long)scanned, (unsigned long)entitlementClasses,
     (unsigned long)JBHookedSet().count];
    [self dumpAdRelatedClasses];
}

// 把 App 自有类里与广告/VIP 相关的类名与方法名写入日志，供后续精确 hook
// 每次 scanRuntime 增量 dump，覆盖启动后懒加载的广告类
+ (void)dumpAdRelatedClasses {
    static NSMutableSet<NSString *> *dumped = nil;
    static dispatch_once_t initToken;
    dispatch_once(&initToken, ^{
        dumped = [NSMutableSet set];
    });
    {
        int count = objc_getClassList(NULL, 0);
        if (count <= 0) {
            return;
        }
        Class *classes = (Class *)malloc(sizeof(Class) * (size_t)count);
        if (classes == NULL) {
            return;
        }
        count = objc_getClassList(classes, count);
        NSMutableArray<NSString *> *lines = [NSMutableArray array];
        NSArray<NSString *> *methodTokens = @[@"ad", @"vip", @"noad", @"privilege",
                                              @"promote", @"reward", @"interstitial",
                                              @"splash", @"free"];
        for (int i = 0; i < count && lines.count < 200; i++) {
            Class cls = classes[i];
            if (!JBIsAppOwnClass(cls)) {
                continue;
            }
            NSString *className = NSStringFromClass(cls);
            NSString *lowerClass = className.lowercaseString;
            BOOL classHit = JBIsEntitlementClass(lowerClass) ||
                            ([lowerClass containsString:@"ad"] ||
                             [lowerClass containsString:@"vip"] ||
                             [lowerClass containsString:@"privilege"] ||
                             [lowerClass containsString:@"promote"] ||
                             [lowerClass containsString:@"reward"] ||
                             [lowerClass containsString:@"interstitial"] ||
                             [lowerClass containsString:@"splash"]);
            unsigned int mcount = 0;
            Method *methods = class_copyMethodList(cls, &mcount);
            NSMutableArray<NSString *> *hits = [NSMutableArray array];
            for (unsigned int j = 0; j < mcount; j++) {
                NSString *mname = NSStringFromSelector(method_getName(methods[j]));
                NSString *lowerMethod = mname.lowercaseString;
                // 过滤 read/load/download 等含 "ad" 子串的普通方法，保留 loadAd 等真广告方法
                BOOL noise = NO;
                for (NSString *bad in @[@"download", @"header", @"thread",
                                        @"pad", @"badge", @"shared", @"add"]) {
                    if ([lowerMethod containsString:bad]) {
                        noise = YES;
                        break;
                    }
                }
                if (!noise && ([lowerMethod hasPrefix:@"read"] || [lowerMethod hasPrefix:@"load"])) {
                    if (![lowerMethod containsString:@"ad"] && ![lowerMethod containsString:@"vip"]) {
                        noise = YES;
                    }
                }
                if (noise) {
                    continue;
                }
                for (NSString *token in methodTokens) {
                    if ([lowerMethod containsString:token]) {
                        [hits addObject:mname];
                        break;
                    }
                }
                if (hits.count >= 24) {
                    break;
                }
            }
            free(methods);
            if ((classHit || hits.count > 0) && hits.count > 0 &&
                ![dumped containsObject:className]) {
                [dumped addObject:className];
                [lines addObject:[NSString stringWithFormat:@"%@ : %@",
                                  className, [hits componentsJoinedByString:@", "]]];
            }
        }
        free(classes);
        if (lines.count > 0) {
            [JBLogger log:@"=== AD/VIP CLASS DUMP (+%lu) ===\n%@",
             (unsigned long)lines.count, [lines componentsJoinedByString:@"\n"]];
        }
    }
}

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
        // 注入瞬间先同步扫一次（等价安卓 onPackageReady），再延迟补扫懒加载类
        [self scanRuntime];
        NSArray<NSNumber *> *delays = @[@0.3, @2.0, @6.0, @12.0, @20.0];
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

@end
