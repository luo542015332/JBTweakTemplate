#import "JBLogger.h"
#include <stdio.h>
#include <sys/stat.h>

static NSString * const kJBLogName = @"JBTweakTemplate.log";
static const unsigned long long kJBLogMaxSize = 512 * 1024;

// 同时写多个全局可见路径，确保 Filza 一定能找到
static NSArray<NSString *> *JBLogPaths(void) {
    static NSArray<NSString *> *paths = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *sandboxDocs = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
        NSMutableArray<NSString *> *candidates = [NSMutableArray arrayWithObjects:
            @"/var/mobile/Documents/JBTweakTemplate.log",
            @"/var/mobile/Media/JBTweakTemplate.log",
            @"/tmp/JBTweakTemplate.log",
            nil];
        NSString *sandboxLog = [sandboxDocs stringByAppendingPathComponent:kJBLogName];
        if (![candidates containsObject:sandboxLog]) {
            [candidates addObject:sandboxLog];
        }
        paths = [candidates copy];
    });
    return paths;
}

@implementation JBLogger

+ (NSString *)logFilePath {
    return @"/var/mobile/Documents/JBTweakTemplate.log";
}

+ (void)log:(NSString *)format, ... {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    NSLog(@"[JBTweakTemplate] %@", message);

    NSString *line = [NSString stringWithFormat:@"%@ [%@] %@\n",
                      [NSDate date], [[NSBundle mainBundle] bundleIdentifier] ?: @"?", message];
    NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
    if (data == nil) {
        return;
    }

    for (NSString *path in JBLogPaths()) {
        const char *cpath = [path fileSystemRepresentation];
        struct stat st;
        if (stat(cpath, &st) == 0 && (unsigned long long)st.st_size > kJBLogMaxSize) {
            remove(cpath);
        }
        FILE *fp = fopen(cpath, "a");
        if (fp == NULL) {
            continue;
        }
        fwrite(data.bytes, 1, data.length, fp);
        fflush(fp);
        fclose(fp);
    }
}

@end
