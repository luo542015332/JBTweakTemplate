#import "AdSuppressor.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

// 判定「这个类名是否属于 App 自己的广告模块」
static BOOL JBIsAdClassName(const char *rawName) {
    if (rawName == NULL) {
        return NO;
    }
    NSString *name = [NSString stringWithUTF8String:rawName].lowercaseString;
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"adview", @"advert", @"adsdk", @"admanager", @"adconfig", @"adslot",
                   @"adbanner", @"splashad", @"nativead", @"interstitialad", @"rewardad",
                   @"pangolin", @"gdtad", @"csjad", @"bunative", @"mtgad", @"baidumobad",
                   @"adfeed", @"adcell", @"aditem", @"adcard", @"adcontainer", @"adsdk",
                   @"adrequest", @"adresponse", @"admodel", @"adinfo", @"adlog"];
    });
    for (NSString *token in tokens) {
        if ([name containsString:token]) {
            return YES;
        }
    }
    return NO;
}

// 判定「这个方法是否属于广告判定（返回是否显示广告）」
static BOOL JBIsAdDecisionSelector(SEL selector) {
    NSString *name = NSStringFromSelector(selector).lowercaseString;
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"isad", @"hasad", @"shouldshowad", @"needshowad", @"canshowad",
                   @"showad", @"isnoad", @"hasnoad", @"isadfree", @"isadless",
                   @"containsad", @"isadvert", @"isads", @"hasadvert"];
    });
    for (NSString *token in tokens) {
        if ([name containsString:token]) {
            return YES;
        }
    }
    return NO;
}

// 判定「这个方法是否返回广告相关数据（URL / 文案 / 图片地址）」
static BOOL JBIsAdDataSelector(SEL selector) {
    NSString *name = NSStringFromSelector(selector).lowercaseString;
    static NSArray<NSString *> *tokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokens = @[@"adurl", @"adlink", @"adimageurl", @"adclickurl", @"adtrackurl",
                   @"adlandingurl", @"admaterial", @"adimage", @"adicon", @"adtitle",
                   @"adsubtitle", @"addesc", @"adtext", @"adbody", @"adid", @"adtype"];
    });
    for (NSString *token in tokens) {
        if ([name containsString:token]) {
            return YES;
        }
    }
    return NO;
}

static id JBReturnNil(id self, SEL _cmd) {
    return nil;
}

static BOOL JBReturnFalse(id self, SEL _cmd) {
    return NO;
}

@implementation JBAdSuppressor

+ (void)hookClass:(Class)cls {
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

        if (JBIsAdDecisionSelector(selector)) {
            if (returnType == 'B' || returnType == 'c') {
                class_replaceMethod(cls, selector, (IMP)JBReturnFalse, types);
                continue;
            }
        } else if (JBIsAdDataSelector(selector)) {
            if (returnType == '@') {
                class_replaceMethod(cls, selector, (IMP)JBReturnNil, types);
                continue;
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
    count = objc_getClassList(classes, count);

    NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
    for (int i = 0; i < count; i++) {
        Class cls = classes[i];
        NSString *name = NSStringFromClass(cls);
        if (!JBIsAdClassName(name.UTF8String)) {
            continue;
        }
        // 只处理目标 App 自身的类，避免动到系统/第三方 SDK 的公共类
        const char *image = class_getImageName(cls);
        if (image != NULL && strstr(image, "/") != NULL) {
            NSString *imageName = [NSString stringWithUTF8String:image];
            if (![imageName containsString:bundleID]) {
                continue;
            }
        }
        [self hookClass:cls];
    }
    free(classes);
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
        [self scanRuntime];
        // App 启动后再扫一次，覆盖延迟加载的类
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self scanRuntime];
        });
    });
}

@end
