#import <Foundation/Foundation.h>

@interface JBAdBlockManager : NSObject

+ (BOOL)enabled;
+ (NSArray<NSString *> *)urlKeywords;
+ (NSArray<NSString *> *)viewClassKeywords;
+ (void)registerProtocol;

@end
