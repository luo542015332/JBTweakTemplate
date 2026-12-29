#import <UIKit/UIKit.h>
#include <stdio.h>
#include <syslog.h>
#import "AdSuppressor.h"
#import "JBLogger.h"

static BOOL JBTweakEnabled(void) {
    CFBooleanRef value = (CFBooleanRef)CFPreferencesCopyAppValue(
        CFSTR("Enabled"), CFSTR("com.local.jbtweaktemplate"));
    BOOL enabled = (value != NULL) ? CFBooleanGetValue(value) : YES;
    if (value != NULL) {
        CFRelease(value);
    }
    return enabled;
}

%ctor {
    // 纯 C 探针：只要 dylib 被 dlopen 就落盘，用来确认注入是否发生
    {
        const char *bundle = [[[NSBundle mainBundle] bundleIdentifier] ?: @"?" UTF8String];
        const char *paths[] = {
            "/var/mobile/Documents/JB_PROBE.txt",
            "/var/mobile/Media/JB_PROBE.txt",
            "/tmp/JB_PROBE.txt"
        };
        for (int i = 0; i < 3; i++) {
            FILE *fp = fopen(paths[i], "w");
            if (fp) {
                fprintf(fp, "JBTweakTemplate CTOR RAN\nbundle=%s\n", bundle ? bundle : "?");
                fclose(fp);
            }
        }
        syslog(LOG_ERR, "[JBTweakTemplate] CTOR PROBE RAN bundle=%s", bundle ? bundle : "?");
    }

    if (JBTweakEnabled()) {
        [JBAdSuppressor install];
    }
    [JBLogger log:@"=== INJECTED === enabled=%d bundle=%@ logPath=%@",
     JBTweakEnabled(), [[NSBundle mainBundle] bundleIdentifier] ?: @"?", [JBLogger logFilePath]];
}
