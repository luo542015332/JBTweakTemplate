#import <Foundation/Foundation.h>

@interface JBAdBlockManager : NSObject

+ (BOOL)enabled;
+ (BOOL)verboseLog;
+ (NSArray<NSString *> *)urlKeywords;
+ (NSArray<NSString *> *)viewClassKeywords;
+ (NSArray<NSString *> *)cellClassKeywords;
+ (BOOL)matchesURL:(NSString *)lowerURL;
+ (BOOL)matchesClassName:(NSString *)className against:(NSArray<NSString *> *)keywords;
+ (void)registerProtocol;

@end
