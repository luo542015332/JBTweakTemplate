#import <UIKit/UIKit.h>
#import "AdBlockManager.h"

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
    CFBooleanRef value = (CFBooleanRef)CFPreferencesCopyAppValue(
        CFSTR("AdBlockVerboseLog"), CFSTR("com.local.jbtweaktemplate"));
    BOOL enabled = (value != NULL) ? CFBooleanGetValue(value) : NO;
    if (value != NULL) {
        CFRelease(value);
    }
    return enabled;
}

static BOOL JBShouldHideView(UIView *view) {
    static NSMutableDictionary<NSString *, NSNumber *> *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [NSMutableDictionary dictionary];
    });

    NSString *name = NSStringFromClass([view class]);
    NSNumber *cached = cache[name];
    if (cached != nil) {
        return cached.boolValue;
    }

    BOOL matched = NO;
    NSString *lower = name.lowercaseString;
    for (NSString *keyword in [JBAdBlockManager viewClassKeywords]) {
        if ([lower containsString:keyword.lowercaseString]) {
            matched = YES;
            break;
        }
    }
    cache[name] = @(matched);
    if (JBVerboseLogEnabled()) {
        NSLog(@"[JBTweakTemplate] view class: %@%@", name, matched ? @" (BLOCKED)" : @"");
    }
    return matched;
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

static void JBApplyHide(UIView *view) {
    view.hidden = YES;
    view.alpha = 0.0;
    view.userInteractionEnabled = NO;
}

%hook UIView

- (void)didMoveToWindow {
    %orig;
    if (JBTweakEnabled() && [JBAdBlockManager enabled] && JBShouldHideView(self)) {
        JBApplyHide(self);
    }
}

%end

%ctor {
    [JBAdBlockManager registerProtocol];
    NSLog(@"[JBTweakTemplate] ctor enabled=%d", JBTweakEnabled());
}
