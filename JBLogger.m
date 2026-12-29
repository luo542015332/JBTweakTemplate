#import "JBLogger.h"

static NSString * const kJBLogName = @"JBTweakTemplate.log";
static const unsigned long long kJBLogMaxSize = 512 * 1024;

@implementation JBLogger

+ (NSString *)logFilePath {
    static NSString *path = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        // 优先 App 沙箱 Documents：沙箱进程必定可写，Filza 以 root 可读取
        NSString *sandboxDocs = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
        NSString *globalDocs = @"/var/mobile/Documents";
        NSArray<NSString *> *candidates = @[sandboxDocs, globalDocs, NSTemporaryDirectory()];
        for (NSString *dir in candidates) {
            if (dir.length == 0) {
                continue;
            }
            [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
            if ([fm isWritableFileAtPath:dir]) {
                path = [dir stringByAppendingPathComponent:kJBLogName];
                break;
            }
        }
        if (path == nil) {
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
