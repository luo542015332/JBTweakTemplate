#import <Foundation/Foundation.h>

@interface JBLogger : NSObject

// 同时写 NSLog 与 /var/mobile/Documents/JBTweakTemplate.log（方便用 Filza 打开查看）
+ (void)log:(NSString *)format, ...;

// 当前日志文件路径（写入失败时回退到沙箱 tmp）
+ (NSString *)logFilePath;

@end
