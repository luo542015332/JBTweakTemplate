#import "AdSuppressor.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

// ---------------------------------------------------------------------------
// 名称匹配表
// ---------------------------------------------------------------------------

// 广告判定类方法：返回 BOOL，命中后强制 NO（App 认为"这里没有广告"）
static NSArray<NSString *> *JBAdDecisionTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"isad", @"hasad", @"isnoad", @"hasnoad", @"isadfree", @"isadless",
                   @"containsad", @"isadvert", @"isads", @"hasadvert",
                   @"shouldshowad", @"needshowad", @"canshowad", @"showad",
                   @"isadvideo", @"isadplay", @"isadepisode", @"isaditem",
                   @"isadvertisement", @"isadtag", @"hasadtag", @"adflag",
                   @"isadslot", @"isadcard", @"isadmob", @"isadnative"];
    });
    return tokens;
}

// 广告数据类方法：返回对象，命中后强制 nil（App 拿不到广告素材/地址）
static NSArray<NSString *> *JBAdDataTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"adurl", @"adlink", @"adclickurl", @"adtrackurl", @"adlandingurl",
                   @"admaterial", @"adimage", @"adcover", @"adcoverurl", @"adimageurl",
                   @"advideourl", @"adplayurl", @"advideoid", @"adcreativeid", @"adid",
                   @"adtitle", @"adsubtitle", @"addesc", @"adtext", @"adbody",
                   @"adicon", @"adlogo", @"adtype", @"adtag", @"adstyle", @"adreport",
                   @"adtarget", @"adlandingpage", @"adgameurl", @"adpackage"];
    });
    return tokens;
}

// 广告列表类方法：返回集合，命中后强制空数组（App 拿不到广告列表）
static NSArray<NSString *> *JBAdListTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"adlist", @"aditems", @"adfeed", @"adcontents", @"adcells",
                   @"getads", @"fetchads", @"requestads", @"loadads", @"queryads",
                   @"admaterials", @"adcards", @"adslots"];
    });
    return tokens;
}

// 广告播放控制类名片段：这些类里的播放/展示入口直接置空
static NSArray<NSString *> *JBAdPlayerClassTokens(void) {
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"adplayer", @"adplay", @"advideoplayer", @"adsplashplayer",
                   @"admedia", @"admanager", @"adcontroller", @"adcontainer",
                   @"admob", @"adslot", @"adview", @"adcard", @"adsdk"];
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

// ---------------------------------------------------------------------------
// 替换实现
// ---------------------------------------------------------------------------

static id JBReturnNil(id self, SEL _cmd) {
    return nil;
}

static BOOL JBReturnFalse(id self, SEL _cmd) {
    return NO;
}

static id JBReturnEmptyArray(id self, SEL _cmd) {
    return @[];
}

static void JBReturnVoid(id self, SEL _cmd) {
}

// ---------------------------------------------------------------------------
// 扫描
// ---------------------------------------------------------------------------

// App 主二进制所在路径前缀，用来区分"App 自己的类"与系统/第三方 SDK 类
static NSString *JBMainImagePrefix(void) {
    static NSString *prefix = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *executable = [[NSBundle mainBundle] executablePath];
        NSString *bundle = [[NSBundle mainBundle] bundlePath];
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        if (executable.length > 0) {
            [parts addObject:executable];
        }
        if (bundle.length > 0) {
            [parts addObject:bundle];
        }
        prefix = parts.firstObject ?: @"";
    });
    return prefix;
}

static BOOL JBIsAppOwnClass(Class cls) {
    const char *image = class_getImageName(cls);
    if (image == NULL) {
        return NO;
    }
    NSString *imageName = [NSString stringWithUTF8String:image];
    NSString *prefix = JBMainImagePrefix();
    if (prefix.length == 0) {
        return NO;
    }
    if ([imageName hasPrefix:prefix]) {
        return YES;
    }
    if ([imageName containsString:[[NSBundle mainBundle] bundleIdentifier]]) {
        return YES;
    }
    return NO;
}

@implementation JBAdSuppressor

+ (void)hookDataMethodsOfClass:(Class)cls {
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
        NSString *name = NSStringFromSelector(selector).lowercaseString;

        if (JBNameContainsToken(name, JBAdListTokens())) {
            if (returnType == '@') {
                class_replaceMethod(cls, selector, (IMP)JBReturnEmptyArray, types);
            }
            continue;
        }
        if (JBNameContainsToken(name, JBAdDecisionTokens())) {
            if (returnType == 'B' || returnType == 'c') {
                class_replaceMethod(cls, selector, (IMP)JBReturnFalse, types);
            }
            continue;
        }
        if (JBNameContainsToken(name, JBAdDataTokens())) {
            if (returnType == '@') {
                class_replaceMethod(cls, selector, (IMP)JBReturnNil, types);
            }
        }
    }
    free(methods);
}

+ (void)hookAdPlayerClass:(Class)cls {
    NSString *className = NSStringFromClass(cls).lowercaseString;
    if (!JBNameContainsToken(className, JBAdPlayerClassTokens())) {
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
        // 只拦无参方法，避免参数签名不匹配
        if (method_getNumberOfArguments(methods[i]) != 2) {
            continue;
        }
        if (types[0] != 'v') {
            continue;
        }
        NSString *name = NSStringFromSelector(selector).lowercaseString;
        if ([name hasPrefix:@"play"] || [name hasPrefix:@"start"] ||
            [name hasPrefix:@"show"] || [name hasPrefix:@"load"] ||
            [name hasPrefix:@"insert"] || [name hasPrefix:@"request"] ||
            [name hasPrefix:@"report"]) {
            class_replaceMethod(cls, selector, (IMP)JBReturnVoid, types);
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
    count = objc_getClassList(classes, count);

    NSUInteger scanned = 0;
    for (int i = 0; i < count; i++) {
        Class cls = classes[i];
        if (!JBIsAppOwnClass(cls)) {
            continue;
        }
        [self hookDataMethodsOfClass:cls];
        [self hookAdPlayerClass:cls];
        scanned++;
    }
    free(classes);
    NSLog(@"[JBTweakTemplate] ad suppressor scanned %lu app classes", (unsigned long)scanned);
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
            NSLog(@"[JBTweakTemplate] ad suppressor disabled");
            return;
        }
        // 后台线程扫描，避免拖慢启动
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            [self scanRuntime];
            // 启动后再扫一次，覆盖延迟加载的类
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                           dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                [self scanRuntime];
            });
        });
    });
}

@end
