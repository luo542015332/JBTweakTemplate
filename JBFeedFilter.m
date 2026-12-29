#import "JBFeedFilter.h"
#import "JBLogger.h"

static NSString * const kJBPrefsDomain = @"com.local.jbtweaktemplate";

static BOOL JBFilterEnabled(void) {
    CFTypeRef value = CFPreferencesCopyAppValue(CFSTR("FeedFilterEnabled"),
                                                (__bridge CFStringRef)kJBPrefsDomain);
    BOOL enabled = (value != NULL && CFGetTypeID(value) == CFBooleanGetTypeID())
        ? CFBooleanGetValue((CFBooleanRef)value) : YES;
    if (value != NULL) {
        CFRelease(value);
    }
    return enabled;
}

// 把 key 归一化：去下划线/连字符/空格，转小写
// ad_type -> adtype, adType -> adtype
static NSString *JBNormalizeKey(NSString *key) {
    if (key.length == 0) {
        return @"";
    }
    NSMutableString *out = [NSMutableString stringWithCapacity:key.length];
    for (NSUInteger i = 0; i < key.length; i++) {
        unichar c = [key characterAtIndex:i];
        if (c == '_' || c == '-' || c == ' ') {
            continue;
        }
        if (c >= 'A' && c <= 'Z') {
            c = (unichar)(c - 'A' + 'a');
        }
        [out appendFormat:@"%C", c];
    }
    return out;
}

// 出现这些字段，说明整个 dict 是一个广告 item / 广告卡片
static NSSet<NSString *> *JBAdMarkerKeys(void) {
    static NSSet<NSString *> *keys = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        keys = [NSSet setWithArray:@[
            @"adtype", @"adid", @"adflag", @"admark", @"adslot", @"adsource",
            @"adscene", @"adpos", @"adposition", @"adstyle", @"adinfo", @"addata",
            @"admaterial", @"adcreative", @"adlanding", @"adclick", @"adurl",
            @"adtitle", @"aditem", @"adcard", @"adfeed", @"adlist", @"adstatus",
            @"adreport", @"adtrack", @"adaction", @"adshow", @"adplay", @"adparam",
            @"adextra", @"adext", @"adunit", @"adnetwork", @"adplatform",
            @"adprovider", @"adexchange", @"adrequest", @"adresponse", @"adconfig",
            @"adtemplate", @"adview", @"adtag", @"adlabel", @"adname", @"adtext",
            @"adimage", @"advideo", @"adicon", @"adlogo", @"adlink", @"adtarget",
            @"adgame", @"adpackage", @"adapp", @"adcta", @"adbutton", @"adclose",
            @"adskip", @"adreward", @"adorder", @"adgroup", @"adindex", @"adcount",
            @"adtime", @"adduration", @"advertid", @"adverttype",
            @"advertinfo", @"advertiser", @"advertisement", @"advtype", @"advid",
            @"isfeedad", @"isnativead", @"isrewardad", @"issplashad", @"isbannerad",
            @"promotiontype", @"promotionid", @"commercialtype", @"commercialflag",
            @"商业类型", @"广告类型", @"广告id", @"广告标识", @"广告位"
        ]];
    });
    return keys;
}

// 这些字段承载广告列表/广告对象，直接从响应里摘掉
static NSSet<NSString *> *JBAdContainerKeys(void) {
    static NSSet<NSString *> *keys = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        keys = [NSSet setWithArray:@[
            @"ads", @"adlist", @"aditems", @"adfeed", @"adfeeds", @"adcards",
            @"adslots", @"adbanner", @"adinfo", @"addata", @"admaterial",
            @"adconfig", @"adresponse", @"admodules", @"adcontainer", @"adwrapper",
            @"advertlist", @"advertitems", @"advertinfo", @"feedads", @"splashads",
            @"rewardads", @"bannerads", @"interstitialads", @"nativeads",
            @"广告列表", @"广告"
        ]];
    });
    return keys;
}

// 布尔型广告标记
static NSSet<NSString *> *JBAdBoolKeys(void) {
    static NSSet<NSString *> *keys = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        keys = [NSSet setWithArray:@[
            @"isad", @"hasad", @"showad", @"isadv", @"isaditem", @"isadcard",
            @"isadfeed", @"isadvideo", @"ad", @"adflag", @"admark", @"needad",
            @"shouldshowad", @"isadvert", @"isadvertisement", @"iscommercial"
        ]];
    });
    return keys;
}

// 表示内容类型的字段
static NSSet<NSString *> *JBContentTypeKeys(void) {
    static NSSet<NSString *> *keys = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        keys = [NSSet setWithArray:@[
            @"type", @"itemtype", @"cardtype", @"contenttype", @"displaytype",
            @"celltype", @"template", @"biztype", @"showtype", @"uitype",
            @"materialtype", @"datasourcetype", @"subtype", @"category",
            @"类型", @"卡片类型", @"内容类型"
        ]];
    });
    return keys;
}

static NSSet<NSString *> *JBAdTypeValues(void) {
    static NSSet<NSString *> *keys = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        keys = [NSSet setWithArray:@[
            @"ad", @"ads", @"advert", @"advertisement", @"nativead", @"feedad",
            @"adcard", @"aditem", @"advideo", @"bannerad", @"splashad",
            @"rewardad", @"interstitialad", @"ad_feed", @"ad_video", @"ad_card",
            @"广告", @"广告卡片", @"插屏广告", @"激励视频", @"信息流广告", @"开屏广告"
        ]];
    });
    return keys;
}

// 游戏落地页 / 直播间广告卡 CTA 文案
static NSArray<NSString *> *JBAdCTATexts(void) {
    static NSArray<NSString *> *texts = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        texts = @[@"点击进入游戏", @"点击进入直播间", @"进入直播间", @"立即下载",
                  @"立即游玩", @"打开应用", @"去下载", @"了解详情", @"立即打开",
                  @"下载试玩", @"进入游戏", @"广告", @"赞助", @"推广"];
    });
    return texts;
}

static NSSet<NSString *> *JBJumpKeys(void) {
    static NSSet<NSString *> *keys = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        keys = [NSSet setWithArray:@[
            @"url", @"link", @"landingurl", @"clickurl", @"targeturl", @"jumpurl",
            @"schema", @"deeplink", @"action", @"actionurl", @"gameurl", @"appurl",
            @"openurl", @"downloadurl", @"landing", @"jump"
        ]];
    });
    return keys;
}

static BOOL JBIsTruthy(id value) {
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value boolValue];
    }
    if ([value isKindOfClass:[NSString class]]) {
        NSString *s = [(NSString *)value lowercaseString];
        return [s isEqualToString:@"1"] || [s isEqualToString:@"true"] || [s isEqualToString:@"yes"];
    }
    return NO;
}

static BOOL JBStringValueMatchesType(id value) {
    if (![value isKindOfClass:[NSString class]]) {
        return NO;
    }
    NSString *s = JBNormalizeKey((NSString *)value);
    return [JBAdTypeValues() containsObject:s];
}

static BOOL JBHasJumpKey(NSDictionary *dict) {
    for (NSString *key in dict) {
        if ([JBJumpKeys() containsObject:JBNormalizeKey(key)]) {
            return YES;
        }
    }
    return NO;
}

// 统计一次响应里去掉了多少广告节点，避免日志刷屏
static void JBReportFiltered(NSUInteger count) {
    static NSUInteger total = 0;
    static NSTimeInterval lastLog = 0;
    total += count;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now - lastLog >= 10.0) {
        lastLog = now;
        [JBLogger log:@"feed filter removed %lu ad nodes (total %lu)",
         (unsigned long)count, (unsigned long)total];
    }
}

@interface JBFeedFilter ()
+ (id)cleanObject:(id)object depth:(NSUInteger)depth budget:(NSUInteger)budget removed:(NSUInteger *)removed;
@end

@implementation JBFeedFilter

+ (BOOL)enabled {
    return JBFilterEnabled();
}

+ (BOOL)isAdNode:(id)node {
    if (![node isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    NSDictionary *dict = (NSDictionary *)node;
    BOOL hasJump = NO;
    for (NSString *key in dict) {
        id value = dict[key];
        NSString *norm = JBNormalizeKey(key);

        if ([JBAdMarkerKeys() containsObject:norm]) {
            return YES;
        }
        if ([JBAdBoolKeys() containsObject:norm] && JBIsTruthy(value)) {
            return YES;
        }
        if ([JBContentTypeKeys() containsObject:norm] && JBStringValueMatchesType(value)) {
            return YES;
        }
        if ([value isKindOfClass:[NSString class]]) {
            NSString *text = (NSString *)value;
            if (text.length == 0 || text.length > 60) {
                continue;
            }
            // "免广告"/"去广告"/"无广告"是权益文案，不是广告本身
            if ([text containsString:@"免广告"] || [text containsString:@"去广告"] ||
                [text containsString:@"无广告"] || [text containsString:@"看广告"]) {
                continue;
            }
            for (NSString *cta in JBAdCTATexts()) {
                if ([text containsString:cta]) {
                    if ([cta isEqualToString:@"广告"] || [cta isEqualToString:@"赞助"] ||
                        [cta isEqualToString:@"推广"]) {
                        // 短角标文案，命中即广告
                        return YES;
                    }
                    if (!hasJump) {
                        hasJump = JBHasJumpKey(dict);
                    }
                    if (hasJump) {
                        return YES;
                    }
                }
            }
        }
    }
    return NO;
}

+ (id)cleanJSONObject:(id)object {
    if (!JBFilterEnabled() || object == nil) {
        return object;
    }
    NSUInteger removed = 0;
    id cleaned = [self cleanObject:object depth:0 budget:8000 removed:&removed];
    if (removed > 0) {
        JBReportFiltered(removed);
    }
    return cleaned ?: object;
}

+ (id)cleanObject:(id)object depth:(NSUInteger)depth budget:(NSUInteger)budget removed:(NSUInteger *)removed {
    if (object == nil || depth > 16 || budget == 0) {
        return object;
    }
    if (![object isKindOfClass:[NSArray class]] && ![object isKindOfClass:[NSDictionary class]]) {
        return object;
    }
    if ([self isAdNode:object]) {
        (*removed)++;
        return nil;
    }

    if ([object isKindOfClass:[NSArray class]]) {
        NSArray *array = (NSArray *)object;
        NSMutableArray *result = [NSMutableArray arrayWithCapacity:array.count];
        NSUInteger left = budget;
        for (id item in array) {
            if (left == 0) {
                [result addObject:item];
                continue;
            }
            id clean = [self cleanObject:item depth:depth + 1 budget:left - 1 removed:removed];
            left = (left > 1) ? left - 1 : 1;
            if (clean != nil) {
                [result addObject:clean];
            }
        }
        return result;
    }

    NSDictionary *dict = (NSDictionary *)object;
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithCapacity:dict.count];
    NSUInteger left = budget;
    for (NSString *key in dict) {
        NSString *norm = JBNormalizeKey(key);
        id value = dict[key];
        if ([JBAdContainerKeys() containsObject:norm]) {
            (*removed)++;
            // 保留键但清空，避免 App 取 nil 时异常
            result[key] = ([value isKindOfClass:[NSArray class]]) ? @[] : @{};
            continue;
        }
        if (left == 0) {
            result[key] = value;
            continue;
        }
        id clean = [self cleanObject:value depth:depth + 1 budget:left - 1 removed:removed];
        left = (left > 1) ? left - 1 : 1;
        if (clean != nil) {
            result[key] = clean;
        }
    }
    return result;
}

@end
