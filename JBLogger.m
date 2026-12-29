#import "JBLogger.h"

static NSString * const kJBLogName = @"JBTweakTemplate.log";
static const unsigned long long kJBLogMaxSize = 512 * 1024;

@implementation JBLogger

+ (NSString *)logFilePath {
    static NSString *path = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *documents = @"/var/mobile/Documents";
        NSFileManager *fm = [NSFileManager defaultManager];
        BOOL writable = NO;
        if ([fm fileExistsAtPath:documents]) {
            writable = [fm isWritableFileAtPath:documents];
        }
        if (writable) {
            path = [documents stringByAppendingPathComponent:kJBLogName];
        } else {
            path = [NSTemporaryDirectory() stringByAppendingPathComponent:kJBLogName];
        }
    });
    return path;
}

+ (void)log:(NSString *)format, ... {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    NSLog(@"[JBTweakTemplate] %@", message);

    NSString *line = [NSString stringWithFormat:@"%@ [%@] %@\n",
                      [NSDate date], [[NSBundle mainBundle] bundleIdentifier] ?: @"?", message];

    NSString *path = [self logFilePath];
    NSFileManager *fm = [NSFileManager defaultManager];

    // 超过上限就清空重写，避免日志无限增长
    NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
    unsigned long long size = [attrs fileSize];
    if (size > kJBLogMaxSize) {
        [fm removeItemAtPath:path error:nil];
    }

    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    if (handle == nil) {
        [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
        handle = [NSFileHandle fileHandleForWritingAtPath:path];
    }
    if (handle == nil) {
        return;
    }
    @try {
        [handle seekToEndOfFile];
        [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    } @catch (NSException *exception) {
    }
    [handle closeFile];
}

@end
