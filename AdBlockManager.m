#import "AdBlockManager.h"

static NSString * const kJBPrefsDomain = @"com.local.jbtweaktemplate";

static id JBPreferenceValue(NSString *key) {
    CFTypeRef value = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kJBPrefsDomain);
    return CFBridgingRelease(value);
}

@interface JBAdBlockProtocol : NSURLProtocol
@end

@implementation JBAdBlockProtocol

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    if (![JBAdBlockManager enabled]) {
        return NO;
    }
    NSString *url = request.URL.absoluteString.lowercaseString;
    if (url.length == 0) {
        return NO;
    }
    if ([JBAdBlockManager matchesURL:url]) {
        if ([JBAdBlockManager verboseLog]) {
            NSLog(@"[JBTweakTemplate] blocked request: %@", request.URL.absoluteString);
        }
        return YES;
    }
    return NO;
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)startLoading {
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL
                                                               statusCode:200
                                                              HTTPVersion:@"HTTP/1.1"
                                                             headerFields:@{@"Content-Type": @"application/octet-stream"}];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocolDidFinishLoading:self];
}

- (void)stopLoading {
}

@end

@implementation JBAdBlockManager

+ (BOOL)enabled {
    id value = JBPreferenceValue(@"AdBlockEnabled");
    return value ? [value boolValue] : YES;
}

+ (BOOL)verboseLog {
    id value = JBPreferenceValue(@"AdBlockVerboseLog");
    return value ? [value boolValue] : NO;
}

+ (NSArray<NSString *> *)urlKeywords {
    id value = JBPreferenceValue(@"AdBlockURLKeywords");
    if ([value isKindOfClass:[NSArray class]] && [(NSArray *)value count] > 0) {
        return value;
    }
    // 默认通用广告域名/路径片段；可用 defaults write 覆盖该 key（无需重编译）
    return @[@"/ad/", @"/ads/", @"adservice", @"adserver", @"admob", @"doubleclick.net",
             @"gdt.qq.com", @"ad.xiaomi.com", @"pangolin", @"csjunion", @"baidumobads",
             @"mintegral", @"unityads", @"vungle", @"inmobi", @"applovin", @"/adx/",
             @"/adfeed", @"/adsdk/", @"adload", @"adinfo", @"adrequest", @"ad_log",
             @"adreport", @"adsplash", @"adlian", @"adapi"];
}

+ (NSArray<NSString *> *)viewClassKeywords {
    id value = JBPreferenceValue(@"AdBlockViewKeywords");
    if ([value isKindOfClass:[NSArray class]] && [(NSArray *)value count] > 0) {
        return value;
    }
    return @[@"adview", @"adbanner", @"advert", @"adsdk", @"splashad",
             @"nativead", @"feedad", @"rewardad", @"bannerad", @"interstitialad",
             @"pangolin", @"csj", @"gdtad", @"bunative", @"mtgad", @"baidumobad",
             @"adcell", @"aditem", @"adslot", @"adcontainer", @"adcard"];
}

+ (NSArray<NSString *> *)cellClassKeywords {
    id value = JBPreferenceValue(@"AdBlockCellKeywords");
    if ([value isKindOfClass:[NSArray class]] && [(NSArray *)value count] > 0) {
        return value;
    }
    return @[@"adcell", @"aditem", @"adsitem", @"adbanner", @"adfeed", @"adcard",
             @"advertcell", @"nativead", @"bannerad", @"splashad"];
}

+ (BOOL)matchesURL:(NSString *)lowerURL {
    for (NSString *keyword in [self urlKeywords]) {
        if ([lowerURL containsString:keyword.lowercaseString]) {
            return YES;
        }
    }
    return NO;
}

+ (BOOL)matchesClassName:(NSString *)className against:(NSArray<NSString *> *)keywords {
    NSString *lower = className.lowercaseString;
    for (NSString *keyword in keywords) {
        if ([lower containsString:keyword.lowercaseString]) {
            return YES;
        }
    }
    return NO;
}

+ (void)registerProtocol {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        [NSURLProtocol registerClass:[JBAdBlockProtocol class]];
    });
}

@end
