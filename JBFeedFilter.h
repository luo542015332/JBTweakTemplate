#import <Foundation/Foundation.h>

@interface JBFeedFilter : NSObject

+ (BOOL)enabled;
+ (BOOL)isAdNode:(id)node;
+ (id)cleanJSONObject:(id)object;

@end
