#import "JBTweakTemplatePreferenceController.h"
#import <Preferences/PSSpecifier.h>

static NSString * const kJBPrefsDomain = @"com.local.jbtweaktemplate";

static id JBGetPreference(NSString *key) {
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kJBPrefsDomain));
}

static void JBSetPreference(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFTypeRef)value, (__bridge CFStringRef)kJBPrefsDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kJBPrefsDomain);
}

@implementation JBTweakTemplatePreferenceController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (NSArray<NSString *> *)parseKeywords:(NSString *)text {
    NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@",;\n"];
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    for (NSString *raw in [text componentsSeparatedByCharactersInSet:separators]) {
        NSString *item = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
        if (item.length > 0 && ![result containsObject:item]) {
            [result addObject:item];
        }
    }
    return result;
}

- (NSString *)joinedKeywordsForKey:(NSString *)key fallback:(NSArray<NSString *> *)fallback {
    id value = JBGetPreference(key);
    NSArray *items = [value isKindOfClass:[NSArray class]] && [(NSArray *)value count] > 0 ? value : fallback;
    return [items componentsJoinedByString:@", "];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    for (PSSpecifier *specifier in [self specifiers]) {
        NSString *key = [specifier propertyForKey:@"key"];
        if ([key isEqualToString:@"AdBlockURLKeywordsText"]) {
            [self setPreferenceValue:[self joinedKeywordsForKey:@"AdBlockURLKeywords" fallback:@[]] specifier:specifier];
        } else if ([key isEqualToString:@"AdBlockViewKeywordsText"]) {
            [self setPreferenceValue:[self joinedKeywordsForKey:@"AdBlockViewKeywords" fallback:@[]] specifier:specifier];
        } else if ([key isEqualToString:@"AdBlockCellKeywordsText"]) {
            [self setPreferenceValue:[self joinedKeywordsForKey:@"AdBlockCellKeywords" fallback:@[]] specifier:specifier];
        }
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    for (PSSpecifier *specifier in [self specifiers]) {
        NSString *key = [specifier propertyForKey:@"key"];
        NSString *arrayKey = nil;
        if ([key isEqualToString:@"AdBlockURLKeywordsText"]) {
            arrayKey = @"AdBlockURLKeywords";
        } else if ([key isEqualToString:@"AdBlockViewKeywordsText"]) {
            arrayKey = @"AdBlockViewKeywords";
        } else if ([key isEqualToString:@"AdBlockCellKeywordsText"]) {
            arrayKey = @"AdBlockCellKeywords";
        }
        if (arrayKey == nil) {
            continue;
        }
        NSString *text = JBGetPreference(key);
        if (![text isKindOfClass:[NSString class]]) {
            continue;
        }
        NSArray<NSString *> *items = [self parseKeywords:text];
        JBSetPreference(arrayKey, items);
        JBSetPreference(key, nil);
    }
}

@end
